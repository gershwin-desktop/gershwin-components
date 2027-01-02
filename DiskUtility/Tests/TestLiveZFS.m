/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The ZFS backend against real pools: dutest* pools on disks made of files
 * (loop devices on Linux, md on FreeBSD), which this program creates and
 * removes. It touches no other disk: the backend it wraps is told of these
 * only. Run as an ordinary user who may use sudo, so the way the application
 * gets administrator rights is exercised too:
 *
 *     cd Tests/Live && gmake && ./obj/t_LiveZFS
 *
 * DU_ZFS_SCRATCH names the folder for the disk files. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import <stdlib.h>
#import <unistd.h>

#import "DUAuthorizationManager.h"
#import "DUErrors.h"
#import "DUPartition.h"
#import "DUPartitionLayout.h"
#import "DUPartitionPlan.h"
#import "DUProcessRunner.h"
#import "DUStorageCapabilities.h"
#import "DUStorageDevice.h"
#import "DUStorageVolume.h"
#import "DUWorkspaceNotifier.h"
#import "DUZFSStorageBackendPrivate.h"
#if defined(__linux__)
#import "DULinuxStorageBackend.h"
typedef DULinuxStorageBackend PlatformBackend;
#else
#import "DUFreeBSDStorageBackend.h"
typedef DUFreeBSDStorageBackend PlatformBackend;
#endif

static const int kDiskCount = 7;
static NSMutableArray *gNodes;
static NSMutableArray *gImages;

static NSString *Root(NSString *tool, NSArray *arguments)
{
    NSError *error = nil;
    DUProcessResult *result = [[DUAuthorizationManager sharedManager]
        runPrivileged:[DUProcessRunner executablePathForName:tool]
                 args:arguments timeout:300.0 error:&error];
    return [result exitedWithStatus:0] ? [result standardOutput] : nil;
}

static NSString *Trim(NSString *text)
{
    return [text stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The platform backend, shown only the disks of this test. */
@interface TestDisks : PlatformBackend
@end

@implementation TestDisks

#if !defined(__linux__)
static NSString *Trim(NSString *text);

/* "Name: value" lines of a geom listing, one dictionary per provider. */
static NSArray *GeomProviders(NSString *tool, NSArray *arguments)
{
    DUProcessResult *result = [DUProcessRunner
        runExecutable:[DUProcessRunner executablePathForName:tool]
            arguments:arguments error:NULL];
    NSMutableArray *providers = [NSMutableArray array];
    BOOL listing = NO;
    for (NSString *line in
             [[result standardOutput] componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"Providers:"]) {
            listing = YES;
        } else if ([line hasPrefix:@"Consumers:"]) {
            listing = NO;
        }
        NSRange colon = [line rangeOfString:@": "];
        if (!listing || colon.location == NSNotFound) {
            continue;
        }
        NSString *key = Trim([line substringToIndex:colon.location]);
        NSString *value = Trim([line substringFromIndex:NSMaxRange(colon)]);
        if ([key hasSuffix:@"Name"]) {
            [providers addObject:[NSMutableDictionary dictionary]];
            key = @"Name";
        }
        [[providers lastObject] setObject:value forKey:key];
    }
    return providers;
}
#endif

- (NSArray *)discoverStorageObjects:(NSError **)error
{
    // The platform hides loop and memory disks, so the rows are built here.
    NSMutableArray *disks = [NSMutableArray array];
#if defined(__linux__)
    Root(@"udevadm", @[ @"settle" ]);
#endif
    for (NSString *node in gNodes) {
#if defined(__linux__)
        DUProcessResult *result = [DUProcessRunner
            runExecutable:[DUProcessRunner executablePathForName:@"lsblk"]
                arguments:@[ @"-J", @"-b", @"-o",
                             @"NAME,PATH,SIZE,FSTYPE,PARTLABEL", node ]
                    error:NULL];
        NSData *data = [[result standardOutput]
            dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *row = [[NSJSONSerialization JSONObjectWithData:data
            options:0 error:NULL][@"blockdevices"] firstObject];
        NSArray *children = row[@"children"];
        unsigned long long size = [row[@"size"] unsignedLongLongValue];
#else
        NSString *unit = [node lastPathComponent];
        NSDictionary *memory =
            [GeomProviders(@"geom", @[ @"md", @"list", unit ]) firstObject];
        unsigned long long size = [memory[@"Mediasize"] longLongValue];
        NSMutableArray *children = [NSMutableArray array];
        for (NSDictionary *part in
                 GeomProviders(@"gpart", @[ @"list", unit ])) {
            [children addObject:@{
                @"path" : [@"/dev/" stringByAppendingString:part[@"Name"]],
                @"size" : part[@"Mediasize"],
                @"partlabel" : part[@"label"] ?: @"",
                @"type" : part[@"type"],
                @"offset" : part[@"offset"],
                @"index" : part[@"index"],
            }];
        }
#endif
        DUStorageDevice *disk = [[[DUStorageDevice alloc]
            initWithIdentifier:[@"test-" stringByAppendingString:node]]
            autorelease];
        [disk setBackendPath:node];
        [disk setDisplayName:[node lastPathComponent]];
        [disk setCapacityBytes:size];
        DUStorageCapabilities *caps =
            [DUStorageCapabilities capabilitiesWithAll:NO];
        [caps setCanErase:YES];
        [caps setCanPartition:YES];
        [disk setCapabilities:caps];
        int index = 0;
        for (NSDictionary *child in children) {
            DUPartition *partition = [[[DUPartition alloc]
                initWithIdentifier:[@"test-" stringByAppendingString:
                                                 child[@"path"]]]
                autorelease];
            [partition setBackendPath:child[@"path"]];
            [partition setDisplayName:[child[@"path"] lastPathComponent]];
            [partition setSizeBytes:[child[@"size"] longLongValue]];
            [partition setIndex:index++];
            if (child[@"index"] != nil) {
                [partition setIndex:[child[@"index"] integerValue]];
                [partition setOffsetBytes:[child[@"offset"] longLongValue]];
                [partition setPartitionType:child[@"type"]];
            }
            if ([child[@"partlabel"] isKindOfClass:[NSString class]]) {
                [partition setName:child[@"partlabel"]];
            }
            DUStorageCapabilities *own =
                [DUStorageCapabilities capabilitiesWithAll:NO];
            [own setCanErase:YES];
            [partition setCapabilities:own];
            if ([child[@"fstype"] isKindOfClass:[NSString class]]) {
                [partition setFilesystemType:child[@"fstype"]];
            }
            [disk addChild:partition];
        }
        [disks addObject:disk];
    }
    return disks;
}

#if !defined(__linux__)
/* The platform sizes partitions from the disk class, which memory disks are
 * not in. */
- (void)partitionDevice:(DUStorageObject *)device
               withPlan:(DUPartitionPlan *)plan
               progress:(void (^)(double, NSString *))progress
             completion:(void (^)(NSError *))completion
{
    NSString *unit = [[device backendPath] lastPathComponent];
    Root(@"gpart", @[ @"destroy", @"-F", unit ]);
    BOOL made = Root(@"gpart", @[ @"create", @"-s", @"gpt", unit ]) != nil;
    for (DUPartition *entry in [plan entries]) {
        made = made && Root(@"gpart", @[ @"add", @"-t", @"freebsd-swap",
            @"-l", [entry name] ?: @"dutest", @"-s",
            [NSString stringWithFormat:@"%llub",
                [entry sizeBytes]], unit ]) != nil;
    }
    completion(made ? nil : DUErrorMake(DUErrorPartitionError,
                                        @"gpart failed"));
}
#endif

@end

static DUZFSStorageBackend *gBackend;

static NSError *Wait(void (^start)(void (^done)(NSError *)))
{
    NSCondition *condition = [[[NSCondition alloc] init] autorelease];
    __block BOOL finished = NO;
    __block NSError *result = nil;
    start(^(NSError *error) {
        [condition lock];
        result = [error retain];
        finished = YES;
        [condition signal];
        [condition unlock];
    });
    [condition lock];
    while (!finished) {
        [condition wait];
    }
    [condition unlock];
    if (result != nil) {
        NSLog(@"(reported) %@ %@", [result localizedDescription],
              [result userInfo][kDUBackendDetailKey]);
    }
    return [result autorelease];
}

static NSError *Do(DUZFSAction *action)
{
    return Wait(^(void (^done)(NSError *)) {
        [gBackend performAction:action progress:^(double p, NSString *m) {}
                     completion:done];
    });
}

static NSArray *Tree(void)
{
    return [gBackend discoverStorageObjects:NULL];
}

static DUZFSPool *Pool(NSString *name)
{
    for (DUStorageObject *root in Tree()) {
        if ([root isKindOfClass:[DUZFSPool class]] &&
            [[(DUZFSPool *)root poolName] isEqualToString:name]) {
            return (DUZFSPool *)root;
        }
    }
    return nil;
}

static DUZFSVolume *Volume(NSString *dataset)
{
    DUZFSPool *pool = Pool([dataset componentsSeparatedByString:@"/"][0]);
    return (DUZFSVolume *)[pool objectForIdentifier:
        [@"zfs-vol-" stringByAppendingString:dataset]];
}

static DUStorageObject *DiskAt(int number)
{
    for (DUStorageObject *root in Tree()) {
        if ([[root backendPath] isEqualToString:gNodes[number]]) {
            return root;
        }
    }
    return nil;
}

static NSString *Property(NSString *name, NSString *property)
{
    return Trim(Root(@"zfs", @[ @"get", @"-H", @"-o", @"value", property,
                                name ]));
}

static BOOL Put(NSString *folder, NSString *file, NSUInteger bytes)
{
    NSMutableData *data = [NSMutableData dataWithLength:bytes];
    arc4random_buf([data mutableBytes], bytes);
    return folder != nil &&
        [data writeToFile:[folder stringByAppendingPathComponent:file]
               atomically:NO];
}

static NSData *Get(NSString *folder, NSString *file)
{
    return [NSData dataWithContentsOfFile:
               [folder stringByAppendingPathComponent:file]];
}

static BOOL Exists(NSString *path)
{
    return [[NSFileManager defaultManager] fileExistsAtPath:path];
}

static NSString *Where(NSString *dataset)
{
    return [Volume(dataset) mountPoint];
}

static NSError *Erase(DUStorageObject *object, NSString *format,
                      NSString *name, NSString *password)
{
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    options[kDUFormatIdentifierKey] = format;
    options[@"name"] = name;
    if (password != nil) {
        options[kDUZFSPasswordKey] = password;
    }
    return Wait(^(void (^done)(NSError *)) {
        [gBackend eraseObject:object options:options
                     progress:^(double p, NSString *m) {} completion:done];
    });
}

static NSError *Check(DUStorageObject *object, BOOL repair)
{
    return Wait(^(void (^done)(NSError *)) {
        void (^progress)(double, NSString *) = ^(double p, NSString *m) {};
        if (repair) {
            [gBackend repairObject:object progress:progress completion:done];
        } else {
            [gBackend verifyObject:object progress:progress completion:done];
        }
    });
}

static NSError *Mount(DUStorageObject *object)
{
    return Wait(^(void (^done)(NSError *)) {
        [gBackend mountObject:object
                   completion:^(NSError *error, NSString *where) {
            done(error);
        }];
    });
}

static NSError *Eject(DUStorageObject *object)
{
    return Wait(^(void (^done)(NSError *)) {
        [gBackend ejectObject:object completion:done];
    });
}

static NSError *Restore(DUStorageObject *from, DUStorageObject *to)
{
    return Wait(^(void (^done)(NSError *)) {
        [gBackend restoreFromSource:from destination:to options:@{}
                           progress:^(double p, NSString *m) {}
                         completion:done];
    });
}

static DUZFSDisk *Leaf(DUZFSPool *pool, int number)
{
    for (DUZFSDisk *disk in [pool flattenedDisks]) {
        if (![disk isGroup] &&
            [[disk devicePath] hasPrefix:gNodes[number]]) {
            return disk;
        }
    }
    return nil;
}

/* Where a disk's label can only be read with administrator rights, an ejected
 * pool is not listed; its partition offers to mount it. */
static NSError *MountEjected(NSString *pool, int disk)
{
    DUZFSPool *known = Pool(pool);
    return Mount(known != nil ? (DUStorageObject *)known
                              : [[DiskAt(disk) children] firstObject]);
}

static void MakeDisks(NSString *folder)
{
    for (int i = 0; i < kDiskCount; i++) {
        NSString *image = [folder stringByAppendingPathComponent:
            [NSString stringWithFormat:@"dutest-%d-%d.img", getpid(), i]];
        [[NSFileManager defaultManager] createFileAtPath:image contents:nil
                                              attributes:nil];
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:image];
        [handle truncateFileAtOffset:320ULL << 20];
        [handle closeFile];
        [gImages addObject:image];
#if defined(__linux__)
        NSString *node = Trim(Root(@"losetup",
                                   @[ @"-fP", @"--show", image ]));
#else
        NSString *unit = Trim(Root(@"mdconfig",
            @[ @"-a", @"-t", @"vnode", @"-f", image ]));
        NSString *node = unit ? [@"/dev/" stringByAppendingString:unit] : nil;
#endif
        if ([node length] < 6) {
            fprintf(stderr, "FATAL: no disk for %s\n", [image UTF8String]);
            exit(2);
        }
        [gNodes addObject:node];
    }
}

/* Only pools that live entirely on the disks made here. */
static void RemoveDisks(void)
{
    NSError *error = nil;
    for (DUZFSPool *pool in [gBackend importedPools:&error]) {
        BOOL ours = [[pool poolName] hasPrefix:@"dutest"];
        for (NSString *path in [pool devicePaths]) {
            BOOL mine = NO;
            for (NSString *node in gNodes) {
                mine = mine || [path hasPrefix:node];
            }
            ours = ours && mine;
        }
        if (ours) {
            // Not with zpool alone: the application tells the desktop, which
            // otherwise warns of a volume pulled out without ejecting.
            NSError *failure = Do([DUZFSAction deletePool:pool]);
            if (failure != nil) {
                fprintf(stderr, "%s: %s\n", [[pool poolName] UTF8String],
                        [[failure localizedDescription] UTF8String]);
                Root(@"zpool", @[ @"destroy", @"-f", [pool poolName] ]);
            }
        }
    }
    for (NSString *node in gNodes) {
#if defined(__linux__)
        Root(@"losetup", @[ @"-d", node ]);
#else
        Root(@"mdconfig", @[ @"-d", @"-u", [node lastPathComponent] ]);
#endif
    }
    for (NSString *image in gImages) {
        [[NSFileManager defaultManager] removeItemAtPath:image error:NULL];
    }
}

int main(void)
{
    @autoreleasepool {
        gNodes = [NSMutableArray array];
        // What NSWorkspace posts on, without the AppKit this tool does not
        // link; the pools made here show up on the desktop of the user.
        [DUWorkspaceNotifier
            setWorkspaceNotificationCenter:
                [NSDistributedNotificationCenter defaultCenter]
                                    sender:@"GSWorkspaceNotification"];
        gImages = [NSMutableArray array];
        NSString *folder = [[[NSProcessInfo processInfo] environment]
            objectForKey:@"DU_ZFS_SCRATCH"];
        if (folder == nil) {
            folder = NSTemporaryDirectory();
        }
        gBackend = [[DUZFSStorageBackend alloc] initWithBackend:
            [[[TestDisks alloc] init] autorelease]];
        MakeDisks(folder);

        START_SET("a disk erased as ZFS")
        PASS(Erase(DiskAt(0), kDUZFSFormat, @"dutestone", nil) == nil,
             "erase makes pool and volume");
        DUZFSVolume *volume = Volume(@"dutestone/dutestone");
        PASS([volume mounted] &&
             [[volume mountPoint] isEqualToString:@"/media/dutestone"],
             "one volume of the same name in the media folder");
        PASS([Property(@"dutestone", @"mounted") isEqualToString:@"no"],
             "the pool itself is not mounted");
        PASS(Put([volume mountPoint], @"mine", 4096), "the user owns it");
        PASS(Leaf(Pool(@"dutestone"), 0) != nil,
             "the pool is on a partition of the disk");
        END_SET("a disk erased as ZFS")

        START_SET("a disk of a pool in use")
        NSData *before = Get(@"/media/dutestone", @"mine");
        DUStorageObject *disk = DiskAt(0);
        PASS(![[disk capabilities] canErase] &&
             ![gBackend supportsOperation:kDUOperationErase forObject:disk],
             "cannot be erased");
        /* What the buttons refuse, the backend refuses itself, also for a
         * tree that does not know yet. */
        DUStorageDevice *stale = [[[DUStorageDevice alloc]
            initWithIdentifier:@"stale"] autorelease];
        [stale setBackendPath:gNodes[0]];
        [stale setCapacityBytes:320ULL << 20];
        [stale setCapabilities:[DUStorageCapabilities capabilitiesWithAll:YES]];
        PASS([Erase(stale, @"ext4", @"x", nil) code] == DUErrorDeviceBusy,
             "erasing it is refused");
        PASS([Erase(stale, kDUZFSFormat, @"dutestx", nil) code]
                 == DUErrorDeviceBusy, "also as ZFS");
        PASS([Do([DUZFSAction createPoolNamed:@"dutestx"
                    layout:kDUZFSLayoutStripe devices:@[ stale ]
                    password:nil]) code] == DUErrorDeviceBusy,
             "and as part of a new pool");
        PASS([Get(@"/media/dutestone", @"mine") isEqualToData:before],
             "the data is still there");
        END_SET("a disk of a pool in use")

        START_SET("volumes")
        PASS(Do([DUZFSAction addVolumeNamed:@"dutestPhotos"
                    to:Pool(@"dutestone") quota:100 << 20 reserve:0
                    compressed:YES password:nil]) == nil, "add a volume");
        PASS(Do([DUZFSAction addVolumeNamed:@"Raw"
                    to:Volume(@"dutestone/dutestPhotos") quota:0 reserve:0
                    compressed:NO password:nil]) == nil, "and one inside it");
        DUZFSVolume *photos = Volume(@"dutestone/dutestPhotos");
        PASS([photos quotaBytes] == 100 << 20 &&
             Volume(@"dutestone/dutestPhotos/Raw") != nil,
             "with quota and nesting");
        PASS(Do([DUZFSAction changeVolume:photos name:@"dutestPictures"
                    quota:0 reserve:8 << 20 compressed:YES]) == nil,
             "rename and resize");
        photos = Volume(@"dutestone/dutestPictures");
        PASS([photos quotaBytes] == 0 && [photos reserveBytes] == 8 << 20 &&
             [photos mounted] &&
             [Volume(@"dutestone/dutestPictures/Raw") mounted], "changed");
        NSString *where = [photos mountPoint];
        PASS(Do([DUZFSAction deleteVolume:photos]) == nil &&
             Volume(@"dutestone/dutestPictures") == nil && !Exists(where),
             "deleted with what is inside, folder and all");
        END_SET("volumes")

        START_SET("encrypted volumes")
        PASS(Do([DUZFSAction addVolumeNamed:@"dutestSecret"
                    to:Pool(@"dutestone") quota:0 reserve:0 compressed:YES
                    password:@"correct horse"]) == nil, "made");
        PASS(Put(Where(@"dutestone/dutestSecret"), @"s", 100), "written to");
        PASS(Do([DUZFSAction
                    lockVolume:Volume(@"dutestone/dutestSecret")]) == nil,
             "locked");
        DUZFSVolume *secret = Volume(@"dutestone/dutestSecret");
        PASS([secret locked] && ![secret mounted], "and unmounted");
        NSError *error = Mount(secret);
        PASS([error code] == DUErrorPermissionDenied &&
             [[error userInfo][@"DUZFSLocked"] boolValue],
             "mounting says it is locked");
        PASS([Do([DUZFSAction unlockVolume:secret password:@"wrong horse"])
                 code] == DUErrorPermissionDenied, "wrong password");
        PASS(Do([DUZFSAction unlockVolume:secret password:@"correct horse"])
                 == nil && [Volume(@"dutestone/dutestSecret") mounted],
             "unlocked");
        PASS(Do([DUZFSAction changePasswordOfVolume:
                    Volume(@"dutestone/dutestSecret")
                    to:@"battery staple"]) == nil, "new password");
        Do([DUZFSAction lockVolume:Volume(@"dutestone/dutestSecret")]);
        PASS(Do([DUZFSAction unlockVolume:Volume(@"dutestone/dutestSecret")
                    password:@"battery staple"]) == nil, "it works");
        END_SET("encrypted volumes")

        START_SET("snapshots")
        Do([DUZFSAction addVolumeNamed:@"dutestWork" to:Pool(@"dutestone")
               quota:0 reserve:0 compressed:YES password:nil]);
        DUZFSVolume *work = Volume(@"dutestone/dutestWork");
        NSString *path = [work mountPoint];
        Put(path, @"a", 1000);
        PASS(Do([DUZFSAction takeSnapshotNamed:@"one" of:work]) == nil,
             "taken");
        NSData *first = Get(path, @"a");
        Put(path, @"a", 2000);
        Do([DUZFSAction takeSnapshotNamed:@"two" of:work]);
        NSArray *snapshots = [gBackend snapshotsOfVolume:work error:NULL];
        PASS([snapshots count] == 2, "listed, oldest first");
        PASS([Get([gBackend folderOfSnapshot:snapshots[0] of:work], @"a")
                 isEqualToData:first], "browsable");
        PASS(Do([DUZFSAction copySnapshot:snapshots[1] of:work
                    toVolumeNamed:@"dutestCopy"]) == nil, "a volume from one");
        PASS([Do([DUZFSAction restoreVolume:work toSnapshot:snapshots[0]]) code]
                 == DUErrorDeviceBusy,
             "restoring would delete a copy's origin: refused");
        PASS([Do([DUZFSAction deleteVolume:
                    Volume(@"dutestone/dutestWork")]) code]
                 == DUErrorDeviceBusy, "so would deleting");
        Do([DUZFSAction deleteVolume:Volume(@"dutestone/dutestCopy")]);
        PASS(Do([DUZFSAction restoreVolume:work toSnapshot:snapshots[0]]) == nil
             && [Get(path, @"a") isEqualToData:first], "restored");
        snapshots = [gBackend snapshotsOfVolume:work error:NULL];
        PASS([snapshots count] == 1 &&
             Do([DUZFSAction deleteSnapshots:snapshots of:work]) == nil &&
             [[gBackend snapshotsOfVolume:work error:NULL] count] == 0,
             "deleted");
        END_SET("snapshots")

        START_SET("erasing a volume")
        Put(Where(@"dutestone/dutestWork"), @"b", 100);
        Root(@"zfs", @[ @"set", @"quota=50M", @"dutestone/dutestWork" ]);
        PASS(Erase(Volume(@"dutestone/dutestWork"), kDUZFSFormat,
                   @"dutestWork", nil) == nil, "erased");
        PASS(Get(Where(@"dutestone/dutestWork"), @"b") == nil &&
             [Volume(@"dutestone/dutestWork") quotaBytes] == 50 << 20,
             "empty, its settings kept");
        PASS(Erase(Volume(@"dutestone/dutestWork"), kDUZFSEncryptedFormat,
                   @"dutestVault", @"correct horse") == nil &&
             [Volume(@"dutestone/dutestVault") encrypted], "now encrypted");
        END_SET("erasing a volume")

        START_SET("an encrypted pool")
        PASS(Erase(DiskAt(6), kDUZFSEncryptedFormat, @"dutestenc",
                   @"correct horse") == nil &&
             [Volume(@"dutestenc/dutestenc") encrypted] &&
             [Volume(@"dutestenc/dutestenc") mounted], "made and mounted");
        PASS(Put(Where(@"dutestenc/dutestenc"), @"e", 100), "written to");
        PASS(Eject(Pool(@"dutestenc")) == nil &&
             ![Pool(@"dutestenc") imported], "ejected");
        NSError *locked = MountEjected(@"dutestenc", 6);
        NSLog(@"(reported) mounting an encrypted pool: %@", locked);
        DUZFSVolume *vault = Volume(@"dutestenc/dutestenc");
        PASS(vault != nil && [vault locked], "locked when mounted again");
        PASS(Do([DUZFSAction unlockVolume:vault password:@"correct horse"])
                 == nil && Get(Where(@"dutestenc/dutestenc"), @"e") != nil,
             "unlocked with its files");
        PASS(Do([DUZFSAction deletePool:Pool(@"dutestenc")]) == nil,
             "deleted");
        END_SET("an encrypted pool")

        START_SET("a disk erased with zeros")
        PASS(Wait(^(void (^done)(NSError *)) {
                 [gBackend eraseObject:DiskAt(6)
                               options:@{
                     kDUFormatIdentifierKey : kDUZFSFormat,
                     @"name" : @"dutestzero",
                     kDUEraseSecurityMethodKey : kDUEraseMethodZerosKey }
                              progress:^(double p, NSString *m) {}
                            completion:done];
             }) == nil && Pool(@"dutestzero") != nil, "overwritten, then used");
        PASS(Do([DUZFSAction deletePool:Pool(@"dutestzero")]) == nil,
             "deleted");
        END_SET("a disk erased with zeros")

        START_SET("mirrors and parity")
        PASS(Do([DUZFSAction createPoolNamed:@"dutestmir"
                    layout:kDUZFSLayoutMirror
                    devices:@[ DiskAt(1), DiskAt(2) ] password:nil]) == nil,
             "a mirrored pool");
        PASS(Do([DUZFSAction createPoolNamed:@"dutestz"
                    layout:kDUZFSLayoutParity1
                    devices:@[ DiskAt(3), DiskAt(4), DiskAt(5) ]
                    password:nil]) == nil, "a parity pool");
        PASS([[Pool(@"dutestmir") localizedLayout] isEqualToString:@"Mirrored"]
             && [[Pool(@"dutestz") localizedLayout]
                    isEqualToString:@"Striped with Parity"], "layouts");
        PASS([Do([DUZFSAction removeDisk:Leaf(Pool(@"dutestz"), 3)
                    ofPool:Pool(@"dutestz")]) code]
                 == DUErrorUnsupportedOperation,
             "no disk comes out of a parity set");
        PASS(Do([DUZFSAction deletePool:Pool(@"dutestz")]) == nil &&
             Pool(@"dutestz") == nil, "deleted");
        DUStorageObject *freed = DiskAt(3);
        PASS([[freed children] count] == 1 &&
#if defined(__linux__)
             [(DUPartition *)[freed children][0] filesystemType] == nil &&
#endif
             [[freed capabilities] canErase], "its partitions are blank");
        END_SET("mirrors and parity")

        START_SET("restore between volumes")
        Put(Where(@"dutestone/dutestone"), @"c", 1 << 20);
        NSData *content = Get(Where(@"dutestone/dutestone"), @"c");
        PASS(Restore(Volume(@"dutestone/dutestone"), Pool(@"dutestmir"))
                 == nil, "copied into another pool");
        DUZFSVolume *copy = nil;
        for (DUStorageObject *row in [Pool(@"dutestmir") flattenObjects]) {
            if ([row isKindOfClass:[DUZFSVolume class]] &&
                ![[(DUZFSVolume *)row datasetName]
                    isEqualToString:@"dutestmir/dutestmir"]) {
                copy = (DUZFSVolume *)row;
            }
        }
        NSString *copyName = [copy datasetName];
        PASS(copy != nil &&
             [Get([copy mountPoint], @"c") isEqualToData:content],
             "with the files");
        PASS(copy != nil &&
             [[gBackend snapshotsOfVolume:copy error:NULL] count] == 0 &&
             [[gBackend snapshotsOfVolume:Volume(@"dutestone/dutestone")
                                    error:NULL] count] == 0,
             "no helper snapshots left");
        Put(Where(@"dutestone/dutestone"), @"d", 100);
        PASS(Restore(Volume(@"dutestone/dutestone"), Volume(copyName)) == nil
             && [Get(Where(@"dutestone/dutestone"), @"d")
                    isEqualToData:Get(Where(copyName), @"d")],
             "replacing a volume");
        PASS([Restore(DiskAt(6), Volume(copyName)) code]
                 == DUErrorUnsupportedOperation,
             "a disk is not copied into a volume");
        Do([DUZFSAction deleteVolume:Volume(copyName)]);
        END_SET("restore between volumes")

        START_SET("check and repair")
        NSString *where = Where(@"dutestmir/dutestmir");
        Put(where, @"big", 60 << 20);
        NSData *big = Get(where, @"big");
        NSString *half = [Leaf(Pool(@"dutestmir"), 2) devicePath];
        PASS(Eject(Pool(@"dutestmir")) == nil &&
             ![Pool(@"dutestmir") imported], "ejected");
        PASS(Pool(@"dutestmir") != nil ||
             [[(DUStorageObject *)[[DiskAt(1) children] firstObject]
                 capabilities] canMount], "and can be mounted again");
        Root(@"dd", @[ @"if=/dev/urandom", [@"of=" stringByAppendingString:half],
                       @"bs=1M", @"seek=8", @"count=200", @"conv=notrunc" ]);
        PASS(MountEjected(@"dutestmir", 1) == nil &&
             [Pool(@"dutestmir") imported], "mounted again");
        PASS(Check(Pool(@"dutestmir"), NO) == nil,
             "the good half repairs the damaged one");
        DUZFSPool *pool = Pool(@"dutestmir");
        PASS([Leaf(pool, 2) checksumErrors] > 0 &&
             [[pool adviceAtDate:[NSDate date]] count] > 0,
             "the errors are counted and reported");
        PASS([Get(where, @"big") isEqualToData:big], "no data lost");
        PASS(Check(pool, YES) == nil &&
             [Leaf(Pool(@"dutestmir"), 2) checksumErrors] == 0,
             "repair forgets old errors and finds none");
        [gBackend setVerifyCancelCheck:^BOOL(void) { return YES; }];
        NSError *error = Check(Pool(@"dutestmir"), NO);
        PASS(error == nil || [error code] == DUErrorCancelled, "can be stopped");
        [gBackend setVerifyCancelCheck:nil];
        END_SET("check and repair")

        START_SET("disks of a pool")
        DUZFSPool *pool = Pool(@"dutestmir");
        PASS(Do([DUZFSAction replaceDisk:Leaf(pool, 2) ofPool:pool
                    with:DiskAt(3)]) == nil, "replace a disk");
        pool = Pool(@"dutestmir");
        PASS(Leaf(pool, 3) != nil && Leaf(pool, 2) == nil,
             "the new one is in, the old one out");
        PASS(Do([DUZFSAction turnDisk:Leaf(pool, 3) ofPool:pool
                    on:NO]) == nil &&
             [Pool(@"dutestmir") health] == DUZFSHealthDegraded, "turn off");
        pool = Pool(@"dutestmir");
        PASS(Do([DUZFSAction turnDisk:Leaf(pool, 3) ofPool:pool
                    on:YES]) == nil &&
             [Pool(@"dutestmir") health] == DUZFSHealthOnline, "and on");
        PASS(Do([DUZFSAction addSpareToPool:Pool(@"dutestmir")
                    device:DiskAt(2)]) == nil, "add a spare");
        pool = Pool(@"dutestmir");
        PASS(Do([DUZFSAction removeDisk:Leaf(pool, 2) ofPool:pool])
                 == nil, "and take it out");
        pool = Pool(@"dutestmir");
        PASS(Do([DUZFSAction mirrorDisk:Leaf(pool, 3) ofPool:pool
                    with:DiskAt(4)]) == nil &&
             [[Pool(@"dutestmir") devicePaths] count] == 3, "a third copy");
        pool = Pool(@"dutestmir");
        PASS(Do([DUZFSAction removeDisk:Leaf(pool, 4) ofPool:pool])
                 == nil && [[Pool(@"dutestmir") devicePaths] count] == 2,
             "and back to two");
        PASS([Do([DUZFSAction addSpaceToPool:Pool(@"dutestmir")
                    devices:@[ DiskAt(4) ]]) code] == DUErrorInvalidArgument,
             "a single disk is not added to mirrors");
        PASS(Do([DUZFSAction addSpaceToPool:Pool(@"dutestmir")
                    devices:@[ DiskAt(4), DiskAt(5) ]]) == nil &&
             [[Pool(@"dutestmir") localizedLayout]
                 isEqualToString:@"Striped and Mirrored"], "a second set");
        END_SET("disks of a pool")

        START_SET("eject and mount a disk")
        // The system cannot eject a loop device; the pool must be out anyway.
        NSError *refused = Eject(DiskAt(0));
        PASS((refused == nil ||
              [[refused userInfo][kDUBackendDetailKey]
                  rangeOfString:@"not ejectable"].location != NSNotFound) &&
             ![Pool(@"dutestone") imported],
             "ejecting the disk ejects its pool");
        PASS(!Exists(@"/media/dutestone"), "no empty mount folder is left");
        PASS([[DiskAt(0) capabilities] canErase],
             "the ejected disk can be erased");
        PASS(MountEjected(@"dutestone", 0) == nil &&
             [Volume(@"dutestone/dutestone") mounted], "mounted again");
        END_SET("eject and mount a disk")

        START_SET("disk and partition rows of an ejected pool")
        Eject(DiskAt(0));
        PASS(Check([[DiskAt(0) children] firstObject], NO) == nil &&
             ![Pool(@"dutestone") imported],
             "the partition is checked and ejected again");
        PASS(Check(DiskAt(0), NO) == nil && ![Pool(@"dutestone") imported],
             "the disk is checked");
        PASS(Check(DiskAt(0), YES) == nil && ![Pool(@"dutestone") imported],
             "the disk is repaired");
        PASS(!Exists(@"/media/dutestone"), "nothing was mounted for it");
        PASS(Mount(DiskAt(0)) == nil &&
             [Volume(@"dutestone/dutestone") mounted], "the disk mounts it");
        PASS(Check(DiskAt(0), NO) == nil &&
             [Volume(@"dutestone/dutestone") mounted],
             "a check of the disk leaves it mounted");
        DUStorageObject *part = [[DiskAt(0) children] firstObject];
        PASS(Wait(^(void (^done)(NSError *)) {
                 [gBackend unmountObject:part completion:done];
             }) == nil && ![Pool(@"dutestone") imported],
             "unmounting the partition ejects the pool");
        PASS(Mount([[DiskAt(0) children] firstObject]) == nil &&
             [Volume(@"dutestone/dutestone") mounted],
             "the partition mounts it");
        END_SET("disk and partition rows of an ejected pool")

        START_SET("partitions")
        DUPartitionLayout *layout = [[[DUPartitionLayout alloc]
            initWithCapacity:320ULL << 20 scheme:@"gpt"] autorelease];
        [layout addPartitionWithSize:100ULL << 20 name:@"dutestpa" error:NULL];
        [layout addPartitionWithSize:100ULL << 20 name:@"dutestpb" error:NULL];
        for (DUPartition *entry in [layout partitions]) {
            [layout setFormat:kDUZFSFormat forPartition:entry];
        }
        DUStorageDevice *disk = (DUStorageDevice *)DiskAt(6);
        DUPartitionPlan *plan = [DUPartitionPlan planFromLayout:layout
            forDevice:disk destructive:YES];
        PASS(Wait(^(void (^done)(NSError *)) {
                 [gBackend partitionDevice:disk withPlan:plan
                                  progress:^(double p, NSString *m) {}
                                completion:done];
             }) == nil && Pool(@"dutestpa") != nil && Pool(@"dutestpb") != nil,
             "each ZFS partition becomes a pool");
        END_SET("partitions")

        RemoveDisks();
    }
    return 0;
}
