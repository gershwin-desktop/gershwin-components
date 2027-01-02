/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "DUDeviceMonitor.h"
#import "DUNotifications.h"
#import "DUErrors.h"
#import "DUMockStorageBackend.h"
#import "DUOperationManager.h"
#import "DUPartition.h"
#import "DUStorageManager.h"
#import "DUStorageDevice.h"
#import "DUStorageObject.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"
#import "TestControllableBackend.h"

static int gPassed = 0;
static int gFailed = 0;

static void Check(BOOL condition, NSString *what)
{
    if (condition) {
        gPassed++;
        printf("  ok   %s\n", what.UTF8String);
    } else {
        gFailed++;
        printf("  FAIL %s\n", what.UTF8String);
    }
    fflush(stdout);
}

// The description is a plain C literal so the assertions read like
// prose rather than like an Objective-C call.
#define PASS(expression__, what__) Check((expression__), @what__)

// Every object in a tree, one level down, so a test can look one up by id.
static DUStorageObject *FindByIdentifier(NSArray *roots, NSString *identifier)
{
    if (identifier.length == 0) {
        return nil;
    }
    for (DUStorageObject *root in roots) {
        if ([root.identifier isEqualToString:identifier]) {
            return root;
        }
        for (DUStorageObject *child in root.children) {
            if ([child.identifier isEqualToString:identifier]) {
                return child;
            }
        }
    }
    return nil;
}

static BOOL Contains(NSArray *roots, NSString *identifier)
{
    return FindByIdentifier(roots, identifier) != nil;
}

// The pristine mock tree minus one root, which is what a poll sees while the
// device in question is unreadable.
static NSArray *WithoutRoot(NSArray *roots, NSString *identifier)
{
    NSMutableArray *kept = [NSMutableArray array];
    for (DUStorageObject *root in roots) {
        if (![root.identifier isEqualToString:identifier]) {
            [kept addObject:root];
        }
    }
    return kept;
}

static DUStorageManager *ManagerFor(DUControllableBackend *backend)
{
    return [[DUStorageManager alloc]
        initWithBackend:backend
         operationManager:[[DUOperationManager alloc] init]];
}

// Turns the run loop for a moment, so work posted to the main thread (the
// topology notification) actually gets delivered before it is counted.
static void PumpRunLoop(NSTimeInterval seconds)
{
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                              beforeDate:[NSDate dateWithTimeIntervalSinceNow:
                                            seconds]];
}

// Refreshes and reports whether the manager announced a topology change.
static BOOL RefreshAnnounces(DUStorageManager *manager)
{
    __block NSUInteger count = 0;
    id observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:DUStorageTopologyDidChangeNotification
                    object:manager
                     queue:nil
                usingBlock:^(NSNotification *note) {
        (void)note;
        count++;
    }];
    [manager refreshWithError:NULL];
    PumpRunLoop(0.05);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    return count > 0;
}

// A pool with one mirrored pair, every call a new tree.
static DUZFSPool *PoolWithDisks(void);

// A verify that only ends when it is told to stop.
@interface DUStoppableBackend : DUControllableBackend
@property (atomic, copy) BOOL (^check)(void);
@end

@implementation DUStoppableBackend
- (BOOL)supportsOperation:(NSString *)op forObject:(DUStorageObject *)object
{
    (void)op;
    (void)object;
    return YES;
}

- (void)setVerifyCancelCheck:(BOOL (^)(void))check
{
    self.check = check;
}

- (void)verifyObject:(DUStorageObject *)object
            progress:(void (^)(double, NSString *))progress
          completion:(void (^)(NSError *))completion
{
    (void)object;
    (void)progress;
    BOOL (^probe)(void) = self.check;
    for (int i = 0; i < 100 && (probe == nil || !probe()); i++) {
        [NSThread sleepForTimeInterval:0.02];
    }
    completion(probe != nil && probe()
                   ? DUErrorMake(DUErrorCancelled, @"stopped") : nil);
}
@end

static DUZFSPool *PoolWithDisks(void)
{
    DUZFSPool *pool = [[DUZFSPool alloc] initWithIdentifier:@"zfs-pool-tank"];
    pool.poolName = @"tank";
    pool.imported = YES;
    pool.health = DUZFSHealthOnline;
    DUZFSDisk *disk = [[DUZFSDisk alloc] init];
    disk.token = @"/dev/sda1";
    disk.kind = @"disk";
    disk.health = DUZFSHealthOnline;
    pool.disks = @[ disk ];
    DUZFSScan *scan = [[DUZFSScan alloc] init];
    pool.scan = scan;
    DUZFSVolume *volume =
        [[DUZFSVolume alloc] initWithIdentifier:@"zfs-tank/Photos"];
    volume.datasetName = @"tank/Photos";
    [pool addChild:volume];
    return pool;
}

static DUZFSPool *FirstPool(NSArray *roots)
{
    for (DUStorageObject *root in roots) {
        if ([root isKindOfClass:[DUZFSPool class]]) {
            return (DUZFSPool *)root;
        }
    }
    return nil;
}

int main(void)
{
    @autoreleasepool {
        // --- no snapshot before the first refresh ---
        DUControllableBackend *freshBackend =
            [[DUControllableBackend alloc] init];
        freshBackend.nextDiscovery = freshBackend.rootObjects;
        DUStorageManager *untouched = ManagerFor(freshBackend);
        PASS(untouched.currentObjects.count == 0,
             "no snapshot before the first refresh");

        // --- a failed refresh keeps the previous snapshot ---
        DUControllableBackend *backend = [[DUControllableBackend alloc] init];
        backend.nextDiscovery = backend.rootObjects;
        DUStorageManager *manager = ManagerFor(backend);
        PASS([manager refreshWithError:NULL] == YES,
             "first refresh publishes a snapshot");
        NSUInteger before = manager.currentObjects.count;
        backend.failNextDiscovery = YES;
        NSError *error = nil;
        PASS([manager refreshWithError:&error] == NO,
             "a failed refresh reports failure");
        PASS(error != nil, "and carries an error");
        PASS(manager.currentObjects.count == before,
             "and keeps the previous snapshot");

        // --- a busy device is carried forward, not deleted ---
        NSString *target = manager.currentObjects.firstObject.identifier;
        PASS(target.length > 0, "the snapshot has a device to work on");
        PASS([manager acquireLock:target error:NULL] == YES,
             "an operation can take the device");
        backend.nextDiscovery = WithoutRoot(backend.rootObjects, target);
        PASS([manager refreshWithError:NULL] == YES,
             "the poll that no longer sees the device still runs");
        PASS(Contains(manager.currentObjects, target),
             "a busy device is carried forward rather than deleted from the UI");
        PASS([manager isBusyIdentifier:target], "and it stays locked");

        // ...and once the operation is done the real state wins again.
        [manager releaseLock:target];
        PASS([manager refreshWithError:NULL] == YES, "a later poll runs");
        PASS(!Contains(manager.currentObjects, target),
             "after the lock is released the device really does disappear");

        // --- a busy subtree keeps its children and its parent link ---
        DUControllableBackend *subtreeBackend =
            [[DUControllableBackend alloc] init];
        subtreeBackend.nextDiscovery = subtreeBackend.rootObjects;
        DUStorageManager *subtreeManager = ManagerFor(subtreeBackend);
        PASS([subtreeManager refreshWithError:NULL] == YES,
             "the subtree fixture publishes a snapshot");
        DUStorageObject *disk = subtreeManager.currentObjects.firstObject;
        NSString *childId = disk.children.firstObject.identifier;
        PASS(childId.length > 0, "the device has a child to protect");
        PASS([subtreeManager acquireLock:childId error:NULL] == YES,
             "the child volume can be locked");
        NSMutableArray *shallow = [NSMutableArray array];
        for (DUStorageObject *root in subtreeBackend.rootObjects) {
            DUStorageDevice *bare = [[DUStorageDevice alloc]
                initWithIdentifier:root.identifier];
            bare.displayName = root.displayName;
            [shallow addObject:bare];
        }
        subtreeBackend.nextDiscovery = shallow;
        PASS([subtreeManager refreshWithError:NULL] == YES,
             "a poll that sees the same disk with no partitions runs");
        DUStorageObject *carried =
            FindByIdentifier(subtreeManager.currentObjects, childId);
        PASS(carried != nil, "the busy child is still in the snapshot");
        PASS(carried.parent != nil,
             "and is still attached to its parent");
        [subtreeManager releaseLock:childId];

        // --- an idle device is NOT protected: the guard must not hide a
        //     genuine change ---
        DUControllableBackend *idleBackend =
            [[DUControllableBackend alloc] init];
        idleBackend.nextDiscovery = idleBackend.rootObjects;
        DUStorageManager *idleManager = ManagerFor(idleBackend);
        PASS([idleManager refreshWithError:NULL] == YES,
             "the idle fixture publishes a snapshot");
        NSString *idleId = idleManager.currentObjects.firstObject.identifier;
        idleBackend.nextDiscovery = WithoutRoot(idleBackend.rootObjects,
                                                idleId);
        PASS([idleManager refreshWithError:NULL] == YES, "the poll runs");
        PASS(!Contains(idleManager.currentObjects, idleId),
             "an idle device that went away is removed");

        // --- a poll that differs only by a busy device is not a change ---
        DUControllableBackend *quietBackend =
            [[DUControllableBackend alloc] init];
        quietBackend.nextDiscovery = quietBackend.rootObjects;
        DUStorageManager *quietManager = ManagerFor(quietBackend);
        PASS([quietManager refreshWithError:NULL] == YES,
             "the quiet fixture publishes a snapshot");
        NSString *quietId = quietManager.currentObjects.firstObject.identifier;
        [quietManager acquireLock:quietId error:NULL];
        quietBackend.nextDiscovery =
            WithoutRoot(quietBackend.rootObjects, quietId);
        // The only difference from the previous snapshot is that a device an
        // operation holds has vanished, so the reconciliation must produce the
        // same tree back and leave the UI exactly as it was.
        PASS([quietManager refreshWithError:NULL] == YES,
             "a poll whose only difference is a busy device still runs");
        PASS(Contains(quietManager.currentObjects, quietId),
             "and leaves the busy device in place");
        [quietManager releaseLock:quietId];

        // --- the lock itself ---
        DUControllableBackend *lockBackend =
            [[DUControllableBackend alloc] init];
        lockBackend.nextDiscovery = lockBackend.rootObjects;
        DUStorageManager *lockManager = ManagerFor(lockBackend);
        PASS([lockManager refreshWithError:NULL] == YES,
             "the lock fixture publishes a snapshot");
        NSString *lockId = lockManager.currentObjects.firstObject.identifier;
        PASS([lockManager acquireLock:lockId error:NULL] == YES,
             "the first lock wins");
        NSError *busyError = nil;
        PASS([lockManager acquireLock:lockId error:&busyError] == NO,
             "a second lock on the same device is refused");
        PASS(busyError != nil && busyError.code == DUErrorDeviceBusy,
             "and it reports the device as busy");
        [lockManager releaseLock:lockId];
        PASS([lockManager acquireLock:lockId error:NULL] == YES,
             "it can be locked again once released");
        [lockManager releaseLock:lockId];

        // --- a volume offers what only its partition can do ---
        {
            DUControllableBackend *backend =
                [[DUControllableBackend alloc] init];
            DUStorageDevice *disk =
                [[DUStorageDevice alloc] initWithIdentifier:@"disk"];
            DUPartition *partition =
                [[DUPartition alloc] initWithIdentifier:@"part"];
            DUStorageVolume *volume =
                [[DUStorageVolume alloc] initWithIdentifier:@"vol"];
            partition.capabilities =
                [DUStorageCapabilities capabilitiesWithAll:NO];
            volume.capabilities =
                [DUStorageCapabilities capabilitiesWithAll:NO];
            partition.capabilities.canCreateImage = YES;
            partition.capabilities.canCreateRAID = YES;
            partition.volume = volume;
            [partition addChild:volume];
            [disk addChild:partition];
            backend.nextDiscovery = @[ disk ];
            [ManagerFor(backend) refreshWithError:NULL];
            PASS(volume.capabilities.canCreateImage &&
                 volume.capabilities.canCreateRAID,
                 "a volume offers what its partition can do");
            PASS(!volume.capabilities.canErase &&
                 !volume.capabilities.canMount,
                 "and nothing neither of them can");
        }

        // --- an ejected disk is started, refreshed and re-resolved ---
        {
            DUControllableBackend *backend =
                [[DUControllableBackend alloc] init];
            DUStorageDevice *asleep =
                [[DUStorageDevice alloc] initWithIdentifier:@"linux-disk-sdb"];
            asleep.mediumEjected = YES;
            DUStorageDevice *awake =
                [[DUStorageDevice alloc] initWithIdentifier:@"linux-disk-sdb"];
            [awake addChild:[[DUPartition alloc]
                                initWithIdentifier:@"linux-part-sdb1"]];
            backend.nextDiscovery = @[ asleep ];
            backend.discoveryAfterStart = @[ awake ];
            DUStorageManager *manager = ManagerFor(backend);
            [manager refreshWithError:NULL];
            DUStorageObject *selected =
                [manager objectForIdentifier:@"linux-disk-sdb"];
            PASS([manager objectNeedsWake:selected],
                 "an ejected disk needs waking");
            PASS(![manager objectNeedsWake:awake],
                 "a disk with its medium does not");

            NSError *error = nil;
            DUStorageObject *fresh = [manager wakeObject:selected error:&error];
            PASS(backend.startCount == 1 &&
                 backend.lastStartedObject == selected,
                 "the backend starts the medium once, for that disk");
            PASS(fresh == awake && fresh.children.count == 1,
                 "the command gets the disk as discovered afterwards");
            PASS([manager objectForIdentifier:@"linux-disk-sdb"] == awake,
                 "the snapshot was refreshed");
            PASS([manager wakeObject:fresh error:NULL] == fresh &&
                 backend.startCount == 1,
                 "a disk with its medium is handed back untouched");

            backend.nextDiscovery = @[ asleep ];
            [manager refreshWithError:NULL];
            backend.failStart = YES;
            error = nil;
            PASS([manager wakeObject:asleep error:&error] == nil &&
                 [error.localizedDescription isEqualToString:@"no medium"],
                 "a disk that does not start reports why");

            backend.failStart = NO;
            backend.nextDiscovery = @[ asleep ];
            backend.discoveryAfterStart = @[ asleep ];
            [manager refreshWithError:NULL];
            error = nil;
            PASS([manager wakeObject:asleep error:&error] == nil &&
                 error != nil,
                 "a disk still without medium after starting is an error");

            backend.discoveryAfterStart = @[ awake ];
            backend.nextDiscovery = @[ asleep ];
            [manager refreshWithError:NULL];
            __block DUStorageObject *delivered = nil;
            __block BOOL onMain = NO;
            [manager wakeObject:asleep
                     completion:^(DUStorageObject *object, NSError *e) {
                (void)e;
                delivered = object;
                onMain = [NSThread isMainThread];
            }];
            for (int i = 0; i < 50 && delivered == nil; i++) {
                PumpRunLoop(0.1);
            }
            PASS(delivered == awake && onMain,
                 "the main-thread form delivers the fresh disk on the main "
                 "thread");
        }

        // --- only a real change is announced ---
        {
            DUControllableBackend *backend =
                [[DUControllableBackend alloc] init];
            DUStorageManager *manager = ManagerFor(backend);
            backend.nextDiscovery = backend.rootObjects;
            [manager refreshWithError:NULL];
            PumpRunLoop(0.05);
            [backend restoreHierarchy];
            backend.nextDiscovery = backend.rootObjects;
            PASS(!RefreshAnnounces(manager),
                 "an identical new tree is no change");
            [backend restoreHierarchy];
            NSArray *reordered =
                [[backend.rootObjects reverseObjectEnumerator] allObjects];
            backend.nextDiscovery = reordered;
            PASS(RefreshAnnounces(manager), "a new order of the disks is one");
            [backend restoreHierarchy];
            NSArray *same =
                [[backend.rootObjects reverseObjectEnumerator] allObjects];
            ((DUStorageObject *)same.firstObject).capabilities.canEject ^= YES;
            backend.nextDiscovery = same;
            PASS(RefreshAnnounces(manager), "a changed capability is one");

            DUStorageDevice *disk =
                [[DUStorageDevice alloc] initWithIdentifier:@"disk-x"];
            backend.nextDiscovery = @[ disk ];
            RefreshAnnounces(manager);
            DUStorageDevice *ejected =
                [[DUStorageDevice alloc] initWithIdentifier:@"disk-x"];
            ejected.mediumEjected = YES;
            backend.nextDiscovery = @[ ejected ];
            PASS(RefreshAnnounces(manager), "an ejected medium is one");
            DUStorageDevice *readOnly =
                [[DUStorageDevice alloc] initWithIdentifier:@"disk-x"];
            readOnly.mediumEjected = YES;
            readOnly.readOnly = YES;
            backend.nextDiscovery = @[ readOnly ];
            PASS(RefreshAnnounces(manager), "a write-protected disk is one");
        }

        // --- what can change in a pool is announced ---
        {
            DUControllableBackend *backend =
                [[DUControllableBackend alloc] init];
            DUStorageManager *manager = ManagerFor(backend);
            backend.nextDiscovery = @[ PoolWithDisks() ];
            RefreshAnnounces(manager);
            backend.nextDiscovery = @[ PoolWithDisks() ];
            PASS(!RefreshAnnounces(manager), "the same pool is no change");

            DUZFSPool *scanning = PoolWithDisks();
            scanning.scan.running = YES;
            scanning.scan.fraction = 0.5;
            backend.nextDiscovery = @[ scanning ];
            PASS(RefreshAnnounces(manager), "a running check is one");

            DUZFSPool *errors = PoolWithDisks();
            errors.disks.firstObject.checksumErrors = 3;
            backend.nextDiscovery = @[ errors ];
            PASS(RefreshAnnounces(manager), "a disk error count is one");

            DUZFSPool *locked = PoolWithDisks();
            ((DUZFSVolume *)locked.children.firstObject).locked = YES;
            backend.nextDiscovery = @[ locked ];
            PASS(RefreshAnnounces(manager), "a locked volume is one");
        }

        // --- Stop reaches a running verify ---
        {
            DUStoppableBackend *backend = [[DUStoppableBackend alloc] init];
            DUStorageManager *manager = ManagerFor(backend);
            backend.nextDiscovery = @[ PoolWithDisks() ];
            [manager refreshWithError:NULL];
            __block NSError *ended = nil;
            [manager verifyObject:manager.currentObjects.firstObject
                       onProgress:nil
                     onCompletion:^(NSError *e) {
                ended = e;
            }
                            error:NULL];
            PumpRunLoop(0.1);
            [manager.operationManager cancelAllOperations];
            for (int i = 0; i < 100 && ended == nil; i++) {
                PumpRunLoop(0.05);
            }
            PASS(ended.code == DUErrorCancelled, "the verify is stopped");
            PASS(backend.check == nil, "and the probe taken back");
        }

        // --- ZFS commands ---
        {
            DUMockStorageBackend *plain = [[DUMockStorageBackend alloc] init];
            DUStorageManager *without = ManagerFor((id)plain);
            PASS([without zfs] == nil, "no pools, no ZFS");

            DUMockStorageBackend *backend =
                [[DUMockStorageBackend alloc] init];
            backend.offersPools = YES;
            DUStorageManager *manager = ManagerFor((id)backend);
            PASS([manager zfs] != nil, "a backend with pools manages ZFS");
            [manager refreshWithError:NULL];
            DUZFSPool *pool = FirstPool(manager.currentObjects);
            PASS(pool != nil, "the mock has a pool");

            DUZFSAction *add = [DUZFSAction addVolumeNamed:@"Fresh" to:pool
                                                     quota:0 reserve:0
                                                compressed:YES
                                                  password:nil];
            __block BOOL done = NO;
            __block BOOL onMain = NO;
            __block BOOL fresh = NO;
            NSError *error = nil;
            DUOperation *operation = [manager performZFSAction:add
                                                    onProgress:nil
                                                  onCompletion:^(NSError *e) {
                done = YES;
                onMain = [NSThread isMainThread];
                for (DUStorageObject *object in
                        [FirstPool(manager.currentObjects) flattenObjects]) {
                    if (e == nil &&
                        [object.displayName isEqualToString:@"Fresh"]) {
                        fresh = YES;
                    }
                }
            }
                                                         error:&error];
            PASS(operation != nil, "the command starts");
            PASS([manager isBusyIdentifier:pool.identifier],
                 "its pool is locked meanwhile");
            for (int i = 0; i < 100 && !done; i++) {
                PumpRunLoop(0.05);
            }
            PASS(done && onMain, "completion arrives on the main thread");
            PASS(fresh, "with the snapshot already refreshed");
            PASS(![manager isBusyIdentifier:pool.identifier],
                 "and the pool free again");
        }

        // --- the monitor starts and stops without wedging ---
        DUControllableBackend *monitorBackend =
            [[DUControllableBackend alloc] init];
        monitorBackend.nextDiscovery = monitorBackend.rootObjects;
        DUStorageManager *monitorManager = ManagerFor(monitorBackend);
        DUDeviceMonitor *monitor =
            [[DUDeviceMonitor alloc] initWithStorageManager:monitorManager];
        [monitor start];
        PumpRunLoop(0.3);
        [monitor stop];
        PASS(YES, "the device monitor starts and stops without wedging");
    }
    printf("\n== summary ==\n  %d passed, %d failed\n", gPassed, gFailed);
    return gFailed == 0 ? 0 : 1;
}
