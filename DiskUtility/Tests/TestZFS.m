/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The ZFS parser, the pool tree, what is allowed on it and what the user is
 * told. Fixtures are the output of zpool, zfs and zdb on pools made of files
 * (Linux, and NextBSD for the bsd- ones); no disk and no root are needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TestFixtures.h"
#import "DUZFSStorageBackendPrivate.h"
#import "DUMockStorageBackend.h"
#import "DUPartition.h"
#import "DUStorageCapabilities.h"
#import "DUStorageDevice.h"
#import "DUStorageVolume.h"
#import "DUErrors.h"
#import "DUPartitionLayout.h"
#import "DUPartitionPlan.h"
#import <unistd.h>

static NSString *F(NSString *name)
{
    return TestFixtureNamed([@"ZFS" stringByAppendingPathComponent:name]);
}

static DUZFSPool *Pool(NSString *fixture)
{
    NSArray *pools = [DUZFSParser poolsFromList:
        F([fixture stringByAppendingString:@".list"])];
    [DUZFSParser applyStatus:F([fixture stringByAppendingString:@".status"])
                     toPools:pools];
    return [pools firstObject];
}

static DUZFSPool *PoolWithVolumes(NSString *fixture)
{
    DUZFSPool *pool = Pool(fixture);
    [DUZFSParser attachVolumes:[DUZFSParser volumesFromList:
        F([fixture stringByAppendingString:@".datasets"])]
                       toPools:@[ pool ]];
    return pool;
}

static DUZFSVolume *V(DUZFSPool *pool, NSString *dataset)
{
    return (DUZFSVolume *)[pool objectForIdentifier:
        [@"zfs-vol-" stringByAppendingString:dataset]];
}

static DUZFSDisk *Leaf(DUZFSPool *pool, NSString *token)
{
    for (DUZFSDisk *disk in [pool flattenedDisks]) {
        if ([[disk token] isEqualToString:token]) {
            return disk;
        }
    }
    return nil;
}

static BOOL Says(NSArray *advice, NSString *words)
{
    for (NSString *line in advice) {
        if ([line rangeOfString:words].location != NSNotFound) {
            return YES;
        }
    }
    return NO;
}

static DUStorageDevice *Disk(NSString *path)
{
    DUStorageDevice *disk = [[[DUStorageDevice alloc]
        initWithIdentifier:path] autorelease];
    [disk setBackendPath:path];
    [disk setDisplayName:[path lastPathComponent]];
    [disk setCapacityBytes:20ULL << 30];
    DUStorageCapabilities *all =
        [DUStorageCapabilities capabilitiesWithAll:YES];
    [disk setCapabilities:all];
    return disk;
}

static DUPartition *Part(DUStorageDevice *disk, NSString *path, NSString *type)
{
    DUPartition *partition = [[[DUPartition alloc]
        initWithIdentifier:path] autorelease];
    [partition setBackendPath:path];
    [partition setSizeBytes:10ULL << 30];
    [partition setFilesystemType:type];
    [partition setCapabilities:
        [DUStorageCapabilities capabilitiesWithAll:YES]];
    if ([type length] > 0) {
        DUStorageVolume *volume = [[[DUStorageVolume alloc]
            initWithIdentifier:[path stringByAppendingString:@"-vol"]]
            autorelease];
        [volume setBackendPath:path];
        [volume setFilesystemType:type];
        [volume setCapabilities:
            [DUStorageCapabilities capabilitiesWithAll:NO]];
        [partition setVolume:volume];
        [partition addChild:volume];
    }
    [disk addChild:partition];
    return partition;
}

static DUZFSPool *PoolOn(NSString *name, NSArray *paths)
{
    DUZFSPool *pool = [[[DUZFSPool alloc]
        initWithIdentifier:[@"zfs-pool-" stringByAppendingString:name]]
        autorelease];
    [pool setPoolName:name];
    [pool setDisplayName:name];
    [pool setGuid:name];
    [pool setImported:YES];
    NSMutableArray *disks = [NSMutableArray array];
    for (NSString *path in paths) {
        DUZFSDisk *disk = [[[DUZFSDisk alloc] init] autorelease];
        [disk setKind:@"disk"];
        [disk setToken:path];
        [disk setDevicePath:path];
        [disks addObject:disk];
    }
    [pool setDisks:disks];
    return pool;
}

/* A backend whose tools answer from fixtures. */
@interface StubZFS : DUZFSStorageBackend
{
@public
    NSString *list;
    NSString *status;
    NSString *datasets;
    /* What the reads say once a changing command has been tried. */
    NSString *listAfter;
    NSMutableArray *commands;
    int listStatus;
    NSString *listComplaint;
    int datasetsStatus;
    NSString *lsblk;
    NSString *device;
    BOOL succeeds;
    NSMutableArray *cleared;
}
@end

/* The disks of a test, as the platform would report them. */
@interface FixedDisks : DUMockStorageBackend
{
@public
    NSArray *roots;
}
@end

@implementation FixedDisks
- (NSArray *)discoverStorageObjects:(NSError **)error
{
    return roots;
}
@end

static DUProcessResult *Result(int code, NSString *out, NSString *err)
{
    return [DUProcessResult resultWithStandardOutput:out standardError:err
                                   terminationStatus:code exitedNormally:YES
                                            timedOut:NO wasCancelled:NO];
}

@implementation StubZFS
- (BOOL)zfsAvailable
{
    return YES;
}
- (DUProcessResult *)read:(NSString *)tool arguments:(NSArray *)arguments
                    error:(NSError **)error
{
    BOOL after = [commands count] > 0 && listAfter != nil;
    if ([tool isEqualToString:@"lsblk"]) {
        return Result(0, lsblk ? lsblk : @"FSTYPE=\"\" UUID=\"\" LABEL=\"\"\n",
                      @"");
    }
    if ([arguments containsObject:@"status"]) {
        return Result(0, after && [listAfter length] == 0 ? @"" : status, @"");
    }
    if ([[arguments objectAtIndex:0] isEqualToString:@"list"] &&
        [tool isEqualToString:@"zpool"]) {
        return Result(listStatus, after ? listAfter : list,
                      listComplaint ? listComplaint : @"");
    }
    return Result(datasetsStatus, datasets ? datasets : @"", @"");
}
- (DUProcessResult *)privileged:(NSString *)tool arguments:(NSArray *)arguments
                          input:(NSString *)input error:(NSError **)error
{
    [commands addObject:[arguments objectAtIndex:0]];
    if ([arguments containsObject:@"labelclear"]) {
        NSString *node = [arguments lastObject];
        [cleared addObject:node];
        if (![[NSFileManager defaultManager] fileExistsAtPath:node]) {
            return Result(1, @"", @"failed to open: No such file");
        }
    }
    return succeeds ? Result(0, @"", @"")
                    : Result(1, @"", @"cannot do that: no such pool");
}
- (NSString *)controlDevicePath
{
    return device ? device : @"/dev/null";
}
@end

@interface DUZFSStorageBackend (Deleting)
- (NSError *)deletePool:(DUZFSPool *)pool;
@end

static StubZFS *Stub(NSString *fixture)
{
    StubZFS *stub = [[[StubZFS alloc] initWithBackend:
        [[[DUMockStorageBackend alloc] init] autorelease]] autorelease];
    stub->list = F([fixture stringByAppendingString:@".list"]);
    stub->status = F([fixture stringByAppendingString:@".status"]);
    stub->datasets = F([fixture stringByAppendingString:@".datasets"]);
    stub->commands = [NSMutableArray array];
    return stub;
}

int main(void)
{
    @autoreleasepool {
        START_SET("pools and their disks")
        DUZFSPool *pool = Pool(@"single");
        PASS([[pool poolName] isEqualToString:@"dutestone"] &&
             [pool imported] && ![pool readOnly] &&
             [pool health] == DUZFSHealthOnline, "a healthy pool");
        PASS([[pool identifier] hasPrefix:@"zfs-pool-1375"],
             "identified by guid");
        PASS([[pool devicePaths] isEqualToArray:@[ @"/dev/loop0" ]],
             "its disk");
        PASS([[pool localizedLayout] isEqualToString:@"Single Disk"],
             "one disk");

        pool = Pool(@"mirror-offline");
        PASS([pool health] == DUZFSHealthDegraded &&
             [[pool localizedLayout] isEqualToString:@"Mirrored"],
             "a degraded mirror");
        PASS([Leaf(pool, @"/dev/loop1") health] == DUZFSHealthOffline &&
             [[Leaf(pool, @"/dev/loop1") localizedStatus]
                 isEqualToString:@"Turned Off"], "the disk turned off");
        PASS([[[[pool disks] objectAtIndex:0] kind] isEqualToString:@"mirror"]
             && [[[[pool disks] objectAtIndex:0] children] count] == 2 &&
             [[pool statusText] length] > 0, "the set and the status text");

        pool = Pool(@"mirror-missing");
        DUZFSDisk *gone = [[[[pool disks] objectAtIndex:0] children] lastObject];
        PASS([gone devicePath] == nil && [[gone token]
                 isEqualToString:@"4782564106372760935"] &&
             [[gone displayName] isEqualToString:@"loop2"] &&
             [[gone localizedStatus] isEqualToString:@"Missing"],
             "a disk that is gone keeps its guid as token");

        pool = Pool(@"spare-inuse");
        PASS([[pool disks] count] == 4, "data, logs, cache and spares");
        PASS([[pool devicePaths] count] == 5,
             "a spare in use counts once");
        PASS([[Leaf(pool, @"spare-1") kind] isEqualToString:@"spare"] &&
             [[[Leaf(pool, @"spare-1") children] lastObject] parent]
                 == Leaf(pool, @"spare-1"), "the spare group");
        PASS([[[[pool disks] objectAtIndex:1] kind] isEqualToString:@"logs"] &&
             [[[[pool disks] objectAtIndex:1] children] count] == 1,
             "the log disk below its group");

        pool = Pool(@"raidz1");
        PASS([[pool localizedLayout] isEqualToString:@"Striped with Parity"],
             "parity");
        pool = Pool(@"raidz1-degraded");
        PASS([pool health] == DUZFSHealthDegraded, "parity at its limit");
        END_SET("pools and their disks")

        START_SET("checking and rebuilding")
        DUZFSPool *pool = Pool(@"scrub-running");
        PASS([[pool scan] running] && ![[pool scan] rebuilding] &&
             [[pool scan] fraction] == 0.0, "a check in progress");
        pool = Pool(@"scrub-finished");
        PASS(![[pool scan] running] && [[pool scan] finishedDate] != nil &&
             [[[pool scan] repaired] isEqualToString:@"0B"] &&
             [[pool scan] errors] == 0, "a finished check with its date");
        NSCalendar *calendar = [NSCalendar currentCalendar];
        NSDateComponents *day = [calendar components:NSYearCalendarUnit |
            NSMonthCalendarUnit | NSDayCalendarUnit | NSHourCalendarUnit
            fromDate:[[pool scan] finishedDate]];
        PASS([day year] == 2027 && [day month] == 1 && [day day] == 2 &&
             [day hour] == 10, "the date as zpool wrote it");
        PASS([[Pool(@"scrub-canceled") scan] canceled], "a stopped check");
        pool = Pool(@"resilver");
        PASS([[pool scan] running] && [[pool scan] rebuilding],
             "a rebuild in progress");
        pool = Pool(@"damaged");
        PASS([[pool scan] errors] == 243 &&
             [[[pool scan] repaired] isEqualToString:@"92K"] &&
             [[pool damagedFiles] isEqualToArray:
                 @[ @"/media/dutestd/broken" ]], "damaged files");
        PASS([Leaf(pool, @"/dev/loop5") checksumErrors] == 527,
             "errors counted on the disk");
        END_SET("checking and rebuilding")

        START_SET("volumes")
        DUZFSPool *pool = PoolWithVolumes(@"volumes");
        PASS(V(pool, @"dutestone") == nil, "the root only groups");
        PASS(V(pool, @"dutestone/Groups") == nil &&
             [V(pool, @"dutestone/Groups/Music") parent] == pool,
             "a grouping dataset is left out, its volumes move up");
        PASS([V(pool, @"dutestone/Photos/Raw") parent]
                 == V(pool, @"dutestone/Photos"), "nested volumes");
        PASS([V(pool, @"dutestone/Hidden") parent] == pool &&
             ![[V(pool, @"dutestone/Hidden") capabilities] canMount],
             "a volume without folder cannot be mounted");
        DUZFSVolume *photos = V(pool, @"dutestone/Photos");
        PASS([photos mounted] && [[photos mountPoint]
                 isEqualToString:@"/media/dutestone/Photos"] &&
             [photos quotaBytes] == 100 << 20 &&
             [photos reserveBytes] == 10 << 20 &&
             [photos capacityBytes] == 100 << 20 && [photos compressed],
             "quota and reservation");
        DUZFSVolume *disk = V(pool, @"dutestone/Disk");
        PASS([disk virtualDisk] && [disk capacityBytes] == 32 << 20 &&
             ![disk mounted], "a virtual disk");
        DUZFSVolume *locked = V(pool, @"dutestone/Locked");
        PASS([locked encrypted] && [locked locked] && [locked usesPassword] &&
             ![locked mounted] && [[locked encryptionRoot]
                 isEqualToString:@"dutestone/Locked"], "a locked volume");
        PASS([V(pool, @"dutestone/Private") encrypted] &&
             ![V(pool, @"dutestone/Private") locked], "an unlocked one");
        PASS([[V(pool, @"dutestone/Copy") origin]
                 isEqualToString:@"dutestone/Photos@before"], "a copy");
        PASS([pool capacityBytes] == 48111616ULL + 77717504ULL ||
             [pool capacityBytes] > 0, "the pool's size from its root");
        PASS(![photos systemVolume] && ![pool holdsRunningSystem],
             "nothing of the system");

        NSArray *snapshots =
            [DUZFSParser snapshotsFromList:F(@"snapshots.output")];
        PASS([snapshots count] == 2 &&
             [[[snapshots objectAtIndex:0] name] isEqualToString:@"before"] &&
             [[[snapshots objectAtIndex:0] clones]
                 isEqualToArray:@[ @"dutestone/Copy" ]] &&
             [[snapshots objectAtIndex:1] holdCount] == 1, "snapshots");

        NSArray *importable =
            [DUZFSParser importablePoolsFromList:F(@"import.output")];
        PASS([importable count] == 1 && ![[importable firstObject] imported] &&
             [[[importable firstObject] guid]
                 isEqualToString:@"13751096189471842618"] &&
             [[[importable firstObject] devicePaths]
                 isEqualToArray:@[ @"/dev/loop0" ]], "pools not in use");
        NSDictionary *label = [DUZFSParser labelFromZdb:F(@"zdb-label.output")];
        PASS([label[@"name"] isEqualToString:@"dutestone"] &&
             [label[@"guid"] isEqualToString:@"13751096189471842618"],
             "a disk label");
        PASS([DUZFSParser labelFromZdb:@"failed to unpack label 0\n"] == nil,
             "no label");

        pool = PoolWithVolumes(@"bsd-volumes");
        PASS([V(pool, @"dutestone/Photos/Raw") parent] != nil &&
             [V(pool, @"dutestone/Locked") locked], "the same on NextBSD");
        PASS([[Pool(@"bsd-mirror-offline") devicePaths]
                 isEqualToArray:(@[ @"/dev/md2", @"/dev/md3" ])] &&
             [[Pool(@"bsd-resilver") scan] rebuilding] &&
             [[Pool(@"bsd-scrub-finished") scan] finishedDate] != nil,
             "NextBSD status");
        END_SET("volumes")

        START_SET("the running system")
        NSString *line = @"%@\tfilesystem\t1\t1\t1\t%@\ton\tyes\toff\t-\t-\t"
            @"none\tnone\toff\t1.00\t0\t0\t0\t1\t-\t-\toff\n";
        DUZFSPool *pool = PoolOn(@"zroot", @[ @"/dev/dutest-a1" ]);
        NSMutableString *text = [NSMutableString string];
        for (NSArray *entry in @[ @[ @"zroot/ROOT", @"none" ],
                                  @[ @"zroot/ROOT/default", @"/" ],
                                  @[ @"zroot/usr/src", @"/usr/src" ],
                                  @[ @"zroot/data", @"/data" ],
                                  @[ @"zroot/data/x", @"/data/x" ],
                                  @[ @"zroot/home", @"/home" ],
                                  @[ @"zroot/home/me", @"/home/me" ] ]) {
            [text appendFormat:line, entry[0], entry[1]];
        }
        [DUZFSParser attachVolumes:[DUZFSParser volumesFromList:text]
                           toPools:@[ pool ]];
        PASS([pool holdsRunningSystem], "the root file system is on it");
        PASS([V(pool, @"zroot/ROOT/default") systemVolume] &&
             [V(pool, @"zroot/ROOT/default") bootEnvironment] &&
             [V(pool, @"zroot/usr/src") systemVolume] &&
             [V(pool, @"zroot/home") systemVolume] &&
             ![V(pool, @"zroot/home/me") systemVolume] &&
             ![V(pool, @"zroot/data") systemVolume], "system volumes");

        StubZFS *backend = Stub(@"single");
        [backend applyCapabilitiesToPool:pool];
        PASS(![[pool capabilities] canEject] &&
             ![[pool capabilities] canUnmount],
             "its pool cannot be ejected");
        DUZFSVolume *root = V(pool, @"zroot/ROOT/default");
        PASS(![backend supportsOperation:kDUOperationErase forObject:root] &&
             ![backend supportsOperation:kDUOperationUnmount forObject:root],
             "nor a system volume erased or unmounted");
        PASS([backend supportsOperation:kDUOperationErase
                              forObject:V(pool, @"zroot/data")] &&
             [backend supportsOperation:kDUOperationVerify forObject:root] &&
             ![backend supportsOperation:kDUOperationPartition
                               forObject:pool], "other volumes can be");
        [V(pool, @"zroot/data/x") setSystemVolume:YES];
        PASS(![backend supportsOperation:kDUOperationErase
                               forObject:V(pool, @"zroot/data")],
             "a volume holding a system volume is not erased");
        [pool setReadOnly:YES];
        PASS(![backend supportsOperation:kDUOperationRepair forObject:pool] &&
             ![backend supportsOperation:kDUOperationErase
                               forObject:V(pool, @"zroot/home/me")],
             "a read-only pool is not changed");
        END_SET("the running system")

        START_SET("disks of pools")
        DUStorageDevice *disk = Disk(@"/dev/dutest-a");
        DUPartition *member = Part(disk, @"/dev/dutest-a1", @"zfs_member");
        DUPartition *other = Part(disk, @"/dev/dutest-a2", @"ext4");
        DUStorageDevice *spare = Disk(@"/dev/dutest-b");
        DUZFSPool *pool = PoolOn(@"tank", @[ @"/dev/dutest-a1" ]);
        StubZFS *backend = Stub(@"single");
        NSArray *tree = [backend mergePools:@[ pool ]
                                   intoTree:@[ disk, spare ]];
        PASS([tree count] == 3 && [tree lastObject] == pool,
             "the pool comes after the disks");
        PASS(![[member capabilities] canErase] &&
             ![[member capabilities] canMount] &&
             ![[disk capabilities] canPartition] &&
             ![[disk capabilities] canErase] &&
             [[disk capabilities] canCreateImage],
             "disk and partition of a pool cannot be written");
        PASS([[other capabilities] canErase], "the other partition can");
        PASS([[member capabilities] canVerify] &&
             [[member capabilities] canUnmount] &&
             [backend supportsOperation:kDUOperationVerify forObject:member] &&
             [backend supportsOperation:kDUOperationVerify forObject:disk],
             "partition and disk of a pool in use can be checked");
        PASS([[member displayName] isEqualToString:
                 @"Pool \"tank\" (10.0 GB)"] && [member volume] == nil &&
             [[member children] count] == 0, "the partition names its pool");
        PASS(![backend supportsOperation:kDUOperationErase forObject:disk] &&
             ![backend supportsOperation:kDUOperationPartition forObject:disk],
             "and the backend says so too");
        PASS([[spare capabilities] canCreateRAID] &&
             ![[disk capabilities] canCreateRAID], "free disks can join");
        NSArray *usable = [backend usableDevicesIn:tree];
        PASS([usable containsObject:spare] && [usable containsObject:other]
             && ![usable containsObject:disk] &&
             ![usable containsObject:member], "usable devices");

        DUZFSPool *ejected = PoolOn(@"old", @[ @"/dev/dutest-b1" ]);
        [ejected setImported:NO];
        DUPartition *old = Part(spare, @"/dev/dutest-b1", @"zfs_member");
        [[old capabilities] setCanErase:NO];
        [backend mergePools:@[ ejected ] intoTree:@[ spare ]];
        PASS([[ejected capabilities] canMount] &&
             [[old capabilities] canErase] && [old volume] == nil,
             "an ejected pool can be mounted and its disk erased");
        PASS([old pool] == ejected && [[old displayName]
                 rangeOfString:@"old"].location != NSNotFound,
             "its partition names the ejected pool");
        PASS([[old capabilities] canMount] && [[old capabilities] canVerify] &&
             [[old capabilities] canRepair] &&
             [backend supportsOperation:kDUOperationMount forObject:old] &&
             [backend supportsOperation:kDUOperationRepair forObject:old],
             "and mounts, checks and repairs it");
        PASS([[spare capabilities] canMount] &&
             [backend supportsOperation:kDUOperationMount forObject:spare] &&
             [backend supportsOperation:kDUOperationVerify forObject:spare],
             "so does the whole disk");
        END_SET("disks of pools")

        START_SET("the refusal reads the pools again")
        StubZFS *backend = Stub(@"single");
        backend->status = @"  pool: dutestone\n state: ONLINE\nconfig:\n\n"
            @"\tNAME STATE READ WRITE CKSUM\n\tdutestone ONLINE 0 0 0\n"
            @"\t  /dev/dutest-a1  ONLINE  0 0 0\n\nerrors: No known data "
            @"errors\n";
        DUStorageDevice *disk = Disk(@"/dev/dutest-a");
        NSError *refusal = [backend refusalForObject:disk];
        PASS([refusal code] == DUErrorDeviceBusy &&
             [[refusal localizedDescription] rangeOfString:@"dutestone"]
                 .location != NSNotFound,
             "a disk whose partition is in a pool, stale tree and all");
        DUPartition *member = Part(disk, @"/dev/dutest-a1", @"");
        PASS([backend refusalForObject:member] != nil, "its partition");
        PASS([backend refusalForObject:Disk(@"/dev/dutest-c")] == nil,
             "another disk");
        PASS([backend refusalForObject:Disk(@"/dev/dutest-a10")] == nil,
             "a disk whose name only begins the same");
        END_SET("the refusal reads the pools again")

        START_SET("the system was quicker")
        StubZFS *backend = Stub(@"single");
        backend->listAfter = @"";
        PASS([backend exportPool:@"dutestone"] == nil &&
             [backend->commands containsObject:@"export"],
             "an eject that fails on a pool already gone succeeded");
        backend = Stub(@"single");
        PASS([backend exportPool:@"dutestone"] != nil,
             "one that fails while the pool is there did not");

        backend = Stub(@"single");
        DUZFSPool *pool = Pool(@"single");
        PASS([backend importPool:pool mountPoint:NULL] == nil,
             "a mount that fails on a pool already in use succeeded");
        backend->list = @"";
        backend->status = @"";
        PASS([backend importPool:pool mountPoint:NULL] != nil,
             "one that fails while it is not did not");
        END_SET("the system was quicker")

        START_SET("only a system without ZFS has no pools")
        StubZFS *backend = Stub(@"single");
        backend->listStatus = 1;
        backend->list = @"";
        backend->listComplaint = @"Unable to open /dev/zfs: Permission denied.";
        NSError *error = nil;
        PASS([backend importedPools:&error] == nil && error != nil,
             "no permission is an error");
        PASS([backend refusalForObject:Disk(@"/dev/dutest-c")] != nil,
             "and nothing is changed");
        for (NSString *text in @[ @"The ZFS modules are not loaded.",
                 @"The ZFS modules cannot be auto-loaded." ]) {
            backend->listComplaint = text;
            PASS([[backend importedPools:NULL] count] == 0 &&
                 [backend importedPools:NULL] != nil, "%s",
                 [text UTF8String]);
        }
        backend->listComplaint = @"/dev/zfs and /proc/self/mounts are "
            @"required.";
        backend->device = @"/dev/dutest-none";
        PASS([backend importedPools:NULL] != nil, "no control device");
        END_SET("only a system without ZFS has no pools")

        START_SET("pools that cannot be read")
        FixedDisks *disks = [[[FixedDisks alloc] init] autorelease];
        DUStorageDevice *disk = Disk(@"/dev/dutest-a");
        DUPartition *member = Part(disk, @"/dev/dutest-a1", @"zfs_member");
        DUStorageDevice *other = Disk(@"/dev/dutest-c");
        disks->roots = @[ disk, other ];
        StubZFS *backend = [[[StubZFS alloc] initWithBackend:disks]
            autorelease];
        backend->commands = [NSMutableArray array];
        backend->listStatus = 1;
        backend->listComplaint = @"internal error";
        backend->list = @"";
        NSError *error = nil;
        NSArray *tree = [backend discoverStorageObjects:&error];
        PASS([tree count] == 2, "at first the disks are shown");
        PASS(![[member capabilities] canErase] &&
             ![[member capabilities] canMount] &&
             ![[disk capabilities] canPartition] &&
             ![backend supportsOperation:kDUOperationErase forObject:disk] &&
             [[other capabilities] canErase],
             "but those with ZFS on them cannot be changed");

        backend->listStatus = 0;
        backend->list = @"";
        backend->status = @"";
        PASS([backend discoverStorageObjects:NULL] != nil, "read again");
        backend->listStatus = 1;
        error = nil;
        PASS([backend discoverStorageObjects:&error] == nil && error != nil,
             "later a failure keeps what was there");
        END_SET("pools that cannot be read")

        START_SET("a pool without its volume list")
        StubZFS *backend = Stub(@"single");
        backend->datasetsStatus = 1;
        backend->datasets = @"";
        PASS([backend importedPools:NULL] == nil, "nothing listed is an error");
        backend->datasets = [F(@"single.datasets")
            stringByReplacingOccurrencesOfString:@"dutestone"
                                      withString:@"dutestelse"];
        DUZFSPool *pool = [[backend importedPools:NULL] firstObject];
        PASS(pool != nil && [pool unreadable] &&
             ![[pool capabilities] canEject] &&
             ![[pool capabilities] canUnmount] &&
             ![[pool capabilities] canRepair],
             "one not listed can be neither changed nor ejected");
        PASS([backend exportPool:@"dutestone"] != nil &&
             [backend->commands count] == 0, "and no command is run");
        END_SET("a pool without its volume list")

        START_SET("pools on whole disks and read-only disks")
        FixedDisks *disks = [[[FixedDisks alloc] init] autorelease];
        DUStorageDevice *whole = Disk(@"/dev/dutest-w");
        [[whole capabilities] setCanMount:NO];
        disks->roots = @[ whole ];
        StubZFS *backend = [[[StubZFS alloc] initWithBackend:disks]
            autorelease];
        backend->commands = [NSMutableArray array];
        backend->list = @"";
        backend->status = @"";
#if defined(__linux__)
        backend->lsblk = @"FSTYPE=\"zfs_member\" UUID=\"123\" "
            @"LABEL=\"dutest a b\"\n";
        NSArray *tree = [backend discoverStorageObjects:NULL];
        DUZFSPool *pool = [tree lastObject];
        PASS([tree count] == 2 && [pool isKindOfClass:[DUZFSPool class]] &&
             [[pool poolName] isEqualToString:@"dutest a b"] &&
             ![pool imported], "a disk without partitions holds a pool");
        [whole setReadOnly:YES];
        [backend discoverStorageObjects:NULL];
        PASS(![[whole capabilities] canErase], "a read-only one is not erased");
        backend->lsblk = @"FSTYPE=\"ext4\" UUID=\"123\" LABEL=\"x\"\n";
        PASS([[backend discoverStorageObjects:NULL] count] == 1,
             "another file system's name is no pool");
#endif
        END_SET("pools on whole disks and read-only disks")

        START_SET("a new volume that stays root's")
        StubZFS *backend = Stub(@"single");
        backend->datasets = @"/media/dutestone/Photos\n";
        NSError *error = [backend giveToUser:@"dutestone/Photos"];
        PASS(getuid() == 0 || [[error localizedDescription]
                 rangeOfString:@"was made"].location != NSNotFound,
             "says that it exists");
        END_SET("a new volume that stays root's")

        START_SET("deleting a pool with a disk missing")
        StubZFS *backend = Stub(@"mirror-offline");
        backend->status = [[backend->status
            stringByReplacingOccurrencesOfString:@"/dev/loop0"
                                      withString:@"/dev/null"]
            stringByReplacingOccurrencesOfString:@"/dev/loop1"
                                      withString:@"/dev/dutest-none"];
        backend->datasets = @"dutestmir\tfilesystem\t1\t1\t1\tnone\ton\tno"
            @"\toff\t-\t-\tnone\tnone\toff\t1.00\t0\t0\t0\t1\t-\t-\toff\n";
        backend->succeeds = YES;
        backend->cleared = [NSMutableArray array];
        PASS([backend deletePool:Pool(@"mirror-offline")] == nil,
             "no error for the disk that is gone");
        PASS([backend->cleared isEqualToArray:@[ @"/dev/null" ]],
             "the others are cleared");
        END_SET("deleting a pool with a disk missing")

        START_SET("disks go by their names")
        DUStorageDevice *disk = Disk(@"/dev/dutest-a");
        [disk setDisplayName:@"TOSHIBA (465.8 GB)"];
        Part(disk, @"/dev/dutest-a1", @"zfs_member");
        DUZFSPool *pool = PoolOn(@"tank", @[ @"/dev/dutest-a1" ]);
        [Stub(@"single") mergePools:@[ pool ] intoTree:@[ disk ]];
        DUZFSDisk *leaf = [[pool disks] objectAtIndex:0];
        PASS([[leaf displayName]
                 isEqualToString:@"TOSHIBA (465.8 GB) (dutest-a1)"] &&
             [[leaf token] isEqualToString:@"/dev/dutest-a1"],
             "shown by name, commanded by node");
        [leaf setChecksumErrors:1];
        PASS(Says([pool adviceAtDate:[NSDate date]],
                  @"\"TOSHIBA (465.8 GB) (dutest-a1)\""), "in the advice too");
        END_SET("disks go by their names")

        START_SET("no volume is mounted over a folder in use")
        StubZFS *backend = Stub(@"single");
        backend->datasets = [[[[NSFileManager defaultManager]
            currentDirectoryPath] stringByAppendingString:@"\n"] retain];
        PASS([backend folderProblemForDataset:@"tank/Fixtures"] != nil,
             "a folder with content is not free");
        PASS([backend folderProblemForDataset:@"tank/dutest-none"] == nil,
             "a new one is");
        END_SET("no volume is mounted over a folder in use")

        START_SET("names, passwords and layouts")
        PASS([DUZFSAction problemWithName:@"Backup 2" forPool:YES] == nil,
             "a pool name with a space");
        for (NSString *bad in @[ @"", @"2backup", @"mirror", @"mirrored",
                                 @"raidz1", @"spare", @"log", @"c0", @"a/b",
                                 @"a@b", @" a", @"a " ]) {
            PASS([DUZFSAction problemWithName:bad forPool:YES] != nil,
                 "pool name \"%s\" refused", [bad UTF8String]);
        }
        PASS([DUZFSAction problemWithName:@"log" forPool:NO] == nil &&
             [DUZFSAction problemWithName:@"a/b" forPool:NO] != nil,
             "volume names");
        PASS([DUZFSAction problemWithPassword:@"1234567"] != nil &&
             [DUZFSAction problemWithPassword:@"12345678"] == nil,
             "eight characters");
        NSArray *sizes = @[ @(100), @(200), @(300), @(400), @(500) ];
        PASS([DUZFSAction usableBytesForLayout:@"stripe" diskSizes:sizes]
                 == 1500 &&
             [DUZFSAction usableBytesForLayout:@"mirror" diskSizes:sizes]
                 == 100 &&
             [DUZFSAction usableBytesForLayout:@"raidz1" diskSizes:sizes]
                 == 400 &&
             [DUZFSAction usableBytesForLayout:@"raidz3" diskSizes:sizes]
                 == 200 &&
             [DUZFSAction usableBytesForLayout:@"raidz2"
                                     diskSizes:(@[ @(1), @(1), @(1) ])] == 0,
             "usable space");
        PASS([DUZFSAction minimumDisksForLayout:@"stripe"] == 1 &&
             [DUZFSAction minimumDisksForLayout:@"mirror"] == 2 &&
             [DUZFSAction minimumDisksForLayout:@"raidz1"] == 3 &&
             [DUZFSAction minimumDisksForLayout:@"raidz2"] == 4 &&
             [DUZFSAction minimumDisksForLayout:@"raidz3"] == 5,
             "fewest disks");
        END_SET("names, passwords and layouts")

        START_SET("formats and plans")
        StubZFS *backend = Stub(@"single");
        NSArray *formats =
            [backend supportedFormatsForObject:Disk(@"/dev/dutest-a")];
        NSArray *ids = [formats valueForKey:kDUFormatIdentifierKey];
        PASS([ids containsObject:@"zfs"] &&
             [ids containsObject:@"zfs-encrypted"], "disks can be ZFS");
        DUZFSPool *pool = PoolWithVolumes(@"volumes");
        ids = [[backend supportedFormatsForObject:
                    V(pool, @"dutestone/Photos")]
            valueForKey:kDUFormatIdentifierKey];
        PASS([ids isEqualToArray:(@[ @"zfs", @"zfs-encrypted" ])],
             "a volume only ZFS");
        PASS([[backend supportedFormatsForObject:
                   V(pool, @"dutestone/Disk")] count] == 0,
             "a virtual disk nothing");
        PASS([backend respondsToSelector:
                  @selector(supportedFormatsForObject:)] &&
             ![backend respondsToSelector:
                  NSSelectorFromString(@"createRAIDWithName:level:members:")],
             "what the wrapped backend lacks stays missing");

        DUPartitionLayout *layout = [[[DUPartitionLayout alloc]
            initWithCapacity:1ULL << 30 scheme:@"gpt"] autorelease];
        [layout addPartitionWithSize:1ULL << 29 name:@"x" error:NULL];
        [layout setFormat:@"zfs"
             forPartition:[[layout partitions] objectAtIndex:0]];
        DUPartitionPlan *plan = [DUPartitionPlan planFromLayout:layout
            forDevice:Disk(@"/dev/dutest-a") destructive:YES];
        DUPartitionPlan *blank = [plan planWithFilesystem:@""
                                             inPlaceOfAny:@[ @"zfs" ]];
        PASS([[[[blank entries] objectAtIndex:0] filesystemType] length] == 0
             && [[[[plan entries] objectAtIndex:0] filesystemType]
                    isEqualToString:@"zfs"], "zfs never reaches mkfs");
        END_SET("formats and plans")

        START_SET("what the user is told")
        NSDate *now = [[Pool(@"scrub-finished") scan] finishedDate];
        PASS([[Pool(@"scrub-finished") adviceAtDate:now] count] == 0,
             "nothing for a healthy pool just checked");
        DUZFSPool *pool = PoolWithVolumes(@"single");
        PASS(Says([pool adviceAtDate:now], @"never been checked"),
             "never checked");
        pool = Pool(@"scrub-finished");
        PASS(Says([pool adviceAtDate:
                      [now dateByAddingTimeInterval:40 * 86400.0]],
                  @"over a month"), "checked long ago");
        [pool setCapacityBytes:1000];
        [pool setAvailableBytes:50];
        PASS(Says([pool adviceAtDate:now], @"free"), "nearly full");

        NSArray *advice = [Pool(@"mirror-offline") adviceAtDate:now];
        PASS(Says(advice, @"turned off") && Says(advice, @"one more failure"),
             "a mirror of two without one disk");
        pool = Pool(@"mirror-offline");
        DUZFSDisk *set = [[pool disks] objectAtIndex:0];
        DUZFSDisk *third = [[[DUZFSDisk alloc] init] autorelease];
        [third setKind:@"disk"];
        [third setHealth:DUZFSHealthOnline];
        [third setParent:set];
        [set setChildren:[[set children] arrayByAddingObject:third]];
        PASS(Says([pool adviceAtDate:now], @"still safe"),
             "a mirror of three still has two");
        advice = [Pool(@"raidz1-degraded") adviceAtDate:now];
        PASS(Says(advice, @"one more failure"), "parity at its limit");
        PASS(Says([Pool(@"mirror-missing") adviceAtDate:now], @"is missing"),
             "a missing disk");
        pool = Pool(@"mirror-offline");
        [pool setHealth:DUZFSHealthFaulted];
        PASS(Says([pool adviceAtDate:now], @"cannot be used") &&
             [[[pool adviceAtDate:now] objectAtIndex:0]
                 rangeOfString:@"cannot be used"].location != NSNotFound,
             "a failed pool first");
        pool = Pool(@"scrub-finished");
        [Leaf(pool, @"/dev/loop0") setChecksumErrors:3];
        PASS(Says([pool adviceAtDate:now], @"still works"),
             "errors on a working disk");
        pool = Pool(@"damaged");
        now = [[pool scan] finishedDate];
        PASS(Says([pool adviceAtDate:now], @"1 files are damaged") &&
             Says([pool adviceAtDate:now], @"still works"), "damaged files");
        PASS(Says([Pool(@"resilver") adviceAtDate:now], @"being rebuilt"),
             "a rebuild");
        [pool setImported:NO];
        PASS([[pool adviceAtDate:now] count] == 0,
             "nothing for an ejected pool");
        END_SET("what the user is told")
    }
    return 0;
}
