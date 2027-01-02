/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUMockStorageBackend.h"
#import "DUFATFormat.h"

#import "DUBackendCapabilities.h"
#import "DUDiskImage.h"
#import "DUErrors.h"
#import "DUOpticalMedia.h"
#import "DUPartition.h"
#import "DUPartitionPlan.h"
#import "DUPartitionTableParser.h"
#import "DUParsing.h"
#import "DURAIDSet.h"
#import "DUStorageCapabilities.h"
#import "DUStorageDevice.h"
#import "DUStorageVolume.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

// Per-step delay cap keeps contract tests fast even though the overall
// verify arc mimics the ~1.5 s feel of a real fsck run.
static const NSTimeInterval kMockStepDelay = 0.05;
static const unsigned long long kMiB = 1024ull * 1024;
static const unsigned long long kGiB = 1024ull * 1024 * 1024;

@interface DUMockStorageBackend ()
@property (nonatomic, strong) NSMutableArray<DUStorageObject *> *roots;
@property (nonatomic, strong) NSRecursiveLock *lock;
// Identifier -> mount point; the single source of truth for mount state so
// objects without model fields (optical media) stay representable.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *mountPoints;
@property (nonatomic, getter=isDegraded) BOOL degraded;
@property (nonatomic, strong) NSMutableArray *pools;
@property (nonatomic) NSUInteger nextSerial;
@property (nonatomic, copy) BOOL (^verifyCancelCheck)(void);
@end

@class DUMockPool;

@interface DUMockStorageBackend (ZFSInternal)
- (void)restorePools;
- (NSArray<DUStorageDevice *> *)poolDisks;
- (DUZFSPool *)modelForPool:(DUMockPool *)pool;
- (NSString *)mockPathForDisk:(NSString *)name;
- (NSError *)applyZFSAction:(DUZFSAction *)action;
- (BOOL)isPoolObject:(DUStorageObject *)object;
- (void)checkPool:(DUStorageObject *)object
          repair:(BOOL)repair
        progress:(void (^)(double, NSString *))progress
      completion:(void (^)(NSError *))completion;
- (NSError *)setMounted:(BOOL)mounted poolObject:(DUStorageObject *)object;
@end

@implementation DUMockStorageBackend

- (NSArray<NSString *> *)expectedToolNames
{
    return @[];
}

- (instancetype)init
{
    if ((self = [super init]) == nil) {
        return nil;
    }
    _roots = [NSMutableArray array];
    _lock = [NSRecursiveLock new];
    _mountPoints = [NSMutableDictionary dictionary];
    _degraded = NO;
    // Off unless asked for, so the disks other tests count stay the same.
    _offersPools = [[[NSProcessInfo processInfo] arguments]
        containsObject:@"--mock-zfs"];
    [self restoreHierarchy];
    return self;
}

+ (instancetype)degradedBackend
{
    DUMockStorageBackend *backend = [[DUMockStorageBackend alloc] init];
    backend.degraded = YES;
    return backend;
}

- (NSArray<DUStorageObject *> *)rootObjects
{
    [self.lock lock];
    NSMutableArray<DUStorageObject *> *snapshot = [self.roots mutableCopy];
    for (DUMockPool *pool in self.pools) {
        [snapshot addObject:[self modelForPool:pool]];
    }
    [self.lock unlock];
    return snapshot;
}

- (void)setOffersPools:(BOOL)offersPools
{
    if (_offersPools != offersPools) {
        _offersPools = offersPools;
        [self restoreHierarchy];
    }
}

- (void)setVerifyCancelCheck:(BOOL (^)(void))check
{
    _verifyCancelCheck = [check copy];
}

#pragma mark - Hierarchy construction

- (void)restoreHierarchy
{
    [self.lock lock];
    [self.roots removeAllObjects];
    [self.mountPoints removeAllObjects];

    DUStorageDevice *internal =
        [self deviceWithIdentifier:@"mock-disk-internal"
                              name:@"Internal Disk"
                          capacity:160 * kGiB
                            scheme:@"gpt"
                        connection:@"SATA"
                          internal:YES
                         removable:NO
                         ejectable:NO
                           optical:NO];
    [self attachPartitionWithIdentifier:@"mock-part-system"
                       volumeIdentifier:@"mock-vol-system"
                             volumeName:@"System"
                                 fstype:@"ext4"
                                  bytes:80 * kGiB
                                 offset:kMiB
                                  index:1
                               bootable:YES
                                mounted:@"/"
                                 toDisk:internal];

    [self attachPartitionWithIdentifier:@"mock-part-data"
                       volumeIdentifier:@"mock-vol-data"
                             volumeName:@"Data"
                                 fstype:@"ext4"
                                  bytes:60 * kGiB
                                 offset:81 * kGiB
                                  index:2
                               bootable:NO
                                mounted:nil
                                 toDisk:internal];

    [self attachPartitionWithIdentifier:@"mock-part-recovery"
                       volumeIdentifier:@"mock-vol-recovery"
                             volumeName:@"Recovery"
                                 fstype:@"vfat"
                                  bytes:19 * kGiB
                                 offset:141 * kGiB
                                  index:3
                               bootable:NO
                                mounted:nil
                                 toDisk:internal];

    DUStorageDevice *external =
        [self deviceWithIdentifier:@"mock-disk-external"
                              name:@"External Disk"
                          capacity:500 * kGiB
                            scheme:@"mbr"
                        connection:@"USB"
                          internal:NO
                         removable:YES
                         ejectable:YES
                           optical:NO];
    [self attachPartitionWithIdentifier:@"mock-part-backup"
                       volumeIdentifier:@"mock-vol-backup"
                             volumeName:@"Backup"
                                 fstype:@"ext4"
                                  bytes:500 * kGiB
                                 offset:kMiB
                                  index:1
                               bootable:NO
                                mounted:nil
                                 toDisk:external];

    DUStorageDevice *drive =
        [self deviceWithIdentifier:@"mock-optical-drive"
                              name:@"Optical Drive"
                          capacity:0
                            scheme:nil
                        connection:@"USB"
                          internal:NO
                         removable:YES
                         ejectable:YES
                           optical:YES];

    DUOpticalMedia *media =
        [[DUOpticalMedia alloc] initWithIdentifier:@"mock-media-installation"];
    media.displayName = @"Installation Media";
    media.mediaType = @"DVD-ROM";
    media.filesystemType = @"iso9660";
    media.capacityBytes = 4500 * kMiB;
    media.usedBytes = media.capacityBytes;
    media.freeBytes = 0;
    media.writable = NO;
    media.ejectable = YES;
    media.backendPath = @"/dev/mock/sr0";
    DUStorageCapabilities *mediaCaps =
        [DUStorageCapabilities capabilitiesWithAll:NO];
    mediaCaps.canVerify = YES;
    mediaCaps.canMount = YES;
    mediaCaps.canEject = YES;
    mediaCaps.canBurn = YES;
    media.capabilities = mediaCaps;
    [drive addChild:media];

    DUDiskImage *image = [[DUDiskImage alloc] initWithIdentifier:@"mock-image"];
    image.displayName =
        [NSString stringWithFormat:@"Disk Image (%@)",
             [DUParsing humanReadableSizeFromBytes:8 * kGiB]];
    image.path = @"~/mock-image.raw";
    image.format = @"raw";
    image.sizeBytes = 8 * kGiB;
    image.readOnly = NO;
    image.backendPath = image.path;
    DUStorageCapabilities *imageCaps =
        [DUStorageCapabilities capabilitiesWithAll:NO];
    imageCaps.canVerify = YES;
    imageCaps.canMount = YES;
    imageCaps.canEject = YES;
    imageCaps.canCreateImage = YES;
    imageCaps.canConvertImage = YES;
    imageCaps.canResizeImage = YES;
    imageCaps.canRestore = YES;
    image.capabilities = imageCaps;

    DUStorageVolume *imageVolume =
        [[DUStorageVolume alloc] initWithIdentifier:@"mock-vol-image-volume"];
    imageVolume.displayName = @"Image Volume";
    imageVolume.filesystemType = @"ext4";
    imageVolume.capacityBytes = 8 * kGiB;
    imageVolume.usedBytes = 0;
    imageVolume.availableBytes = 8 * kGiB;
    imageVolume.fileCount = NSNotFound;
    imageVolume.folderCount = NSNotFound;
    imageVolume.backendPath = @"/dev/mock/loop0";
    DUStorageCapabilities *ivCaps =
        [DUStorageCapabilities capabilitiesWithAll:NO];
    ivCaps.canVerify = YES;
    ivCaps.canRepair = YES;
    ivCaps.canErase = YES;
    ivCaps.canMount = YES;
    ivCaps.canResize = YES;
    ivCaps.canRestore = YES;
    imageVolume.capabilities = ivCaps;
    image.backingVolume = imageVolume;
    // The model documents that backingVolume doubles as a child so outline
    // browsers show it as a row.
    [image addChild:imageVolume];

    DURAIDSet *raid = [[DURAIDSet alloc] initWithIdentifier:@"mock-raid-mirror"];
    raid.displayName =
        [NSString stringWithFormat:@"Mirror Set (%@)",
             [DUParsing humanReadableSizeFromBytes:160 * kGiB]];
    raid.raidLevel = @"mirror";
    raid.members = @[ internal, external ];
    raid.capacityBytes = 160 * kGiB;
    raid.status = @"healthy";
    raid.degraded = NO;
    DUStorageCapabilities *raidCaps =
        [DUStorageCapabilities capabilitiesWithAll:NO];
    raidCaps.canVerify = YES;
    raidCaps.canRepair = YES;
    raidCaps.canErase = YES;
    raidCaps.canPartition = YES;
    raidCaps.canRestore = YES;
    raid.capabilities = raidCaps;

    [self.roots addObjectsFromArray:@[ internal, external, drive, image, raid ]];
    self.pools = nil;
    if (self.offersPools) {
        [self.roots addObjectsFromArray:[self poolDisks]];
        for (DUStorageObject *child in internal.children) {
            child.backendPath =
                [@"/dev/mock/" stringByAppendingString:child.identifier];
        }
        for (DUStorageObject *child in external.children) {
            child.backendPath =
                [@"/dev/mock/" stringByAppendingString:child.identifier];
        }
        [self restorePools];
    }
    [self.lock unlock];
}

- (DUStorageDevice *)deviceWithIdentifier:(NSString *)identifier
                                     name:(NSString *)name
                                 capacity:(unsigned long long)capacity
                                   scheme:(NSString *)scheme
                               connection:(NSString *)connection
                                 internal:(BOOL)internal
                                removable:(BOOL)removable
                                ejectable:(BOOL)ejectable
                                  optical:(BOOL)optical
{
    DUStorageDevice *device =
        [[DUStorageDevice alloc] initWithIdentifier:identifier];
    // Human sizes come from the shared parser so mock and real backends
    // render identically.
    device.displayName =
        [NSString stringWithFormat:@"%@ (%@)", name,
             [DUParsing humanReadableSizeFromBytes:capacity]];
    device.devicePath = [@"/dev/mock/" stringByAppendingString:identifier];
    device.connectionType = connection;
    device.connectionIsInternal = internal;
    device.capacityBytes = capacity;
    device.removable = removable;
    device.ejectable = ejectable;
    device.readOnly = NO;
    device.partitionScheme = scheme;
    device.healthStatus = @"healthy";
    device.smartStatus = DUStorageSmartStatusVerified;
    device.optical = optical;
    device.mediaPresent = optical;

    DUStorageCapabilities *caps = [DUStorageCapabilities capabilitiesWithAll:NO];
    caps.canVerify = YES;
    caps.canPartition = !optical;
    caps.canErase = !optical;
    caps.canEject = ejectable;
    caps.canCreateImage = YES;
    caps.canRestore = YES;
    caps.canBurn = optical;
    device.capabilities = caps;
    return device;
}

- (void)attachPartitionWithIdentifier:(NSString *)identifier
                     volumeIdentifier:(NSString *)volumeIdentifier
                           volumeName:(NSString *)name
                               fstype:(NSString *)fstype
                                bytes:(unsigned long long)bytes
                               offset:(unsigned long long)offset
                                index:(NSInteger)index
                             bootable:(BOOL)bootable
                              mounted:(NSString *)mountPoint
                               toDisk:(DUStorageDevice *)disk
{
    DUStorageVolume *volume =
        [[DUStorageVolume alloc] initWithIdentifier:volumeIdentifier];
    volume.displayName = name;
    volume.filesystemType = fstype;
    volume.capacityBytes = bytes;
    volume.usedBytes = bytes / 3;
    volume.availableBytes = bytes - volume.usedBytes;
    volume.readOnly = NO;
    volume.fileCount = NSNotFound;
    volume.folderCount = NSNotFound;
    DUStorageCapabilities *caps = [DUStorageCapabilities capabilitiesWithAll:NO];
    caps.canVerify = YES;
    caps.canRepair = YES;
    caps.canErase = YES;
    caps.canResize = YES;
    caps.canRestore = YES;
    caps.canToggleJournaling = [fstype isEqualToString:@"ext4"];
    if (mountPoint != nil) {
        self.mountPoints[volumeIdentifier] = mountPoint;
        volume.mounted = YES;
        volume.mountPoint = mountPoint;
        caps.canMount = NO;
        caps.canUnmount = YES;
    } else {
        caps.canMount = YES;
        caps.canUnmount = NO;
    }
    volume.capabilities = caps;

    DUPartition *partition =
        [[DUPartition alloc] initWithIdentifier:identifier];
    partition.displayName =
        [NSString stringWithFormat:@"%@ (%@)", name,
             [DUParsing humanReadableSizeFromBytes:bytes]];
    partition.index = index;
    partition.offsetBytes = offset;
    partition.sizeBytes = bytes;
    partition.name = name;
    partition.partitionType = fstype;
    partition.filesystemType = fstype;
    partition.bootable = bootable;
    partition.volume = volume;
    // The partition row itself carries verify/repair/erase so selecting
    // either row in the browser gates operations identically.
    DUStorageCapabilities *partCaps = [DUStorageCapabilities capabilitiesWithAll:NO];
    partCaps.canVerify = YES;
    partCaps.canRepair = YES;
    partCaps.canErase = YES;
    partCaps.canRestore = YES;
    partition.capabilities = partCaps;

    [disk addChild:partition];
}

#pragma mark - Discovery and capability reporting

- (NSArray *)discoverStorageObjects:(NSError **)error
{
    if (self.isDegraded) {
        if (error != NULL) {
            *error = DUErrorMake(
                DUErrorDiscoveryFailed,
                NSLocalizedString(@"Storage management is not available "
                                   @"on this system. No compatible storage "
                                   @"backend was detected.",
                                   nil));
        }
        return nil;
    }
    NSArray<DUStorageObject *> *roots = self.rootObjects;
    if (self.offersPools) {
        NSArray<DUStorageObject *> *usable = [self usableDevicesIn:roots];
        for (DUStorageObject *root in roots) {
            for (DUStorageObject *object in [root flattenObjects]) {
                object.capabilities.canCreateRAID =
                    [usable indexOfObjectIdenticalTo:object] != NSNotFound;
            }
        }
    }
    return roots;
}

- (NSDictionary *)capabilitiesReport
{
    DUBackendReport *report = [[DUBackendReport alloc] init];
    [report setAll:!self.isDegraded];
    return [report reportDictionary];
}

- (NSArray<NSDictionary *> *)supportedFormatsForObject:(DUStorageObject *)object
{
    if (object == nil || object.capabilities.canErase == NO) {
        return @[];
    }

    NSMutableArray<NSString *> *identifiers = [@[ @"ext4", @"ext3", @"ext2",
        @"exfat", @"ntfs", @"ufs" ] mutableCopy];
    BOOL inPool = [object isKindOfClass:[DUZFSVolume class]];
    if (inPool) {
        [identifiers removeAllObjects];
    }
    if (self.offersPools) {
        [identifiers addObjectsFromArray:
            @[ kDUZFSFormat, kDUZFSEncryptedFormat ]];
    }
    NSMutableArray<NSDictionary *> *formats = [NSMutableArray array];
    for (NSString *identifier in identifiers) {
        NSString *title = [identifier isEqualToString:kDUZFSFormat] ? @"ZFS"
            : [identifier isEqualToString:kDUZFSEncryptedFormat]
                ? NSLocalizedString(@"ZFS (Encrypted)", nil)
                : [DUPartitionTableParser filesystemDisplayName:identifier];
        [formats addObject:@{
            kDUFormatIdentifierKey : identifier,
            kDUFormatDisplayNameKey : title,
            kDUFormatCanFormatKey : @YES,
        }];
    }
    if (!inPool) {
        [formats addObjectsFromArray:
            [DUFATFormat formatDescriptorsToolAvailable:YES]];
    }
    return formats;
}

#pragma mark - Operation gating

- (BOOL)supportsOperation:(NSString *)op forObject:(DUStorageObject *)object
{
    if (op == nil || object == nil || object.capabilities == nil) {
        return NO;
    }
    // Degraded mode rejects everything, even if a caller passes an object
    // obtained elsewhere.
    if (self.isDegraded) {
        return NO;
    }
    DUStorageCapabilities *caps = object.capabilities;

    if ([op isEqualToString:kDUOperationVerify]) return caps.canVerify;
    if ([op isEqualToString:kDUOperationRepair]) return caps.canRepair;
    if ([op isEqualToString:kDUOperationErase]) return caps.canErase;
    if ([op isEqualToString:kDUOperationPartition]) return caps.canPartition;
    if ([op isEqualToString:kDUOperationMount]) return caps.canMount;
    if ([op isEqualToString:kDUOperationUnmount]) return caps.canUnmount;
    if ([op isEqualToString:kDUOperationEject]) return caps.canEject;
    if ([op isEqualToString:kDUOperationRestore]) return caps.canRestore;
    if ([op isEqualToString:kDUOperationBurn]) return caps.canBurn;
    if ([op isEqualToString:kDUOperationCreateImage]) return caps.canCreateImage;
    if ([op isEqualToString:kDUOperationConvertImage]) return caps.canConvertImage;
    if ([op isEqualToString:kDUOperationResizeImage]) return caps.canResizeImage;
    if ([op isEqualToString:kDUOperationToggleJournaling]) return caps.canToggleJournaling;
    return NO;
}

- (NSError *)gateForOperation:(NSString *)op onObject:(DUStorageObject *)object
{
    if (object == nil) {
        return DUErrorMake(DUErrorInvalidArgument,
                           NSLocalizedString(@"No object selected.", nil));
    }
    if (![self supportsOperation:op forObject:object]) {
        return DUErrorMake(
            DUErrorUnsupportedOperation,
            [NSString stringWithFormat:
                 NSLocalizedString(@"\"%@\" cannot be performed on %@.",
                                   nil),
                 op, object.displayName ?: NSLocalizedString(@"this item", nil)]);
    }
    return nil;
}

#pragma mark - Simulated long-running operations

// Runs work() on a private thread with an autorelease pool. Callbacks are
// delivered on that worker thread; the UI layer marshals to main itself.
- (void)spawnWork:(void (^)(void))work
{
    NSThread *worker = [[NSThread alloc] initWithBlock:^{
        @autoreleasepool {
            work();
        }
    }];
    worker.name = @"DU mock op";
    [worker start];
}

- (void)simulateSteps:(NSUInteger)count
              message:(NSString *)message
             progress:(void (^)(double, NSString *))progress
{
    for (NSUInteger i = 1; i <= count; i++) {
        [NSThread sleepForTimeInterval:kMockStepDelay];
        if (progress != NULL) {
            progress((double)i / (double)count, message);
        }
    }
}

- (void)verifyObject:(DUStorageObject *)object
             progress:(void (^)(double, NSString *))progress
           completion:(void (^)(NSError *))completion
{
    NSError *gate = [self gateForOperation:kDUOperationVerify onObject:object];
    if (gate != nil) {
        if (completion != NULL) {
            completion(gate);
        }
        return;
    }
    if ([self isPoolObject:object]) {
        [self checkPool:object repair:NO progress:progress completion:completion];
        return;
    }

    [self spawnWork:^{
        [self simulateSteps:30
                    message:NSLocalizedString(@"Verifying volume...", nil)
                   progress:progress];
        // The "broken" marker exercises failure paths without real damage.
        NSError *error = nil;
        if ([object.identifier rangeOfString:@"broken"].location != NSNotFound) {
            error = DUErrorMake(DUErrorVerificationFailed,
                                NSLocalizedString(
                                    @"The filesystem was found to be damaged.",
                                    nil));
        }
        if (completion != NULL) {
            completion(error);
        }
    }];
}

- (void)repairObject:(DUStorageObject *)object
             progress:(void (^)(double, NSString *))progress
           completion:(void (^)(NSError *))completion
{
    NSError *gate = [self gateForOperation:kDUOperationRepair onObject:object];
    if (gate != nil) {
        if (completion != NULL) {
            completion(gate);
        }
        return;
    }
    if ([self isPoolObject:object]) {
        [self checkPool:object repair:YES progress:progress completion:completion];
        return;
    }

    [self spawnWork:^{
        [self simulateSteps:24
                    message:NSLocalizedString(@"Repairing filesystem...", nil)
                   progress:progress];
        NSError *error = nil;
        if ([object.identifier rangeOfString:@"broken"].location != NSNotFound) {
            error = DUErrorMake(DUErrorRepairFailed,
                                NSLocalizedString(
                                    @"The filesystem could not be repaired.",
                                    nil));
        }
        if (completion != NULL) {
            completion(error);
        }
    }];
}

- (void)eraseObject:(DUStorageObject *)object
            options:(NSDictionary *)options
           progress:(void (^)(double, NSString *))progress
         completion:(void (^)(NSError *))completion
{
    NSError *gate = [self gateForOperation:kDUOperationErase onObject:object];
    if (gate != nil) {
        if (completion != NULL) {
            completion(gate);
        }
        return;
    }

    NSString *newFstype = options[kDUFormatIdentifierKey];
    BOOL zeros =
        [options[kDUEraseSecurityMethodKey] isEqualTo:kDUEraseMethodZerosKey];

    [self spawnWork:^{
        NSString *wipeMessage =
            zeros ? NSLocalizedString(@"Writing zeros over the volume...", nil)
                  : NSLocalizedString(@"Erasing volume...", nil);
        [self simulateSteps:zeros ? 20 : 10
                    message:wipeMessage
                   progress:progress];

        if ([newFstype isEqualToString:kDUZFSFormat] ||
            [newFstype isEqualToString:kDUZFSEncryptedFormat]) {
            // Erasing as ZFS makes a pool and one volume of that name.
            NSString *name = options[@"name"] ?: object.displayName;
            DUZFSAction *action = [DUZFSAction
                createPoolNamed:name
                         layout:kDUZFSLayoutStripe
                        devices:@[ [object.parent isKindOfClass:
                            [DUPartition class]] ? object.parent : object ]
                       password:options[kDUZFSPasswordKey]];
            [self.lock lock];
            NSError *error = [self applyZFSAction:action];
            [self.lock unlock];
            if (completion != NULL) {
                completion(error);
            }
            return;
        }

        [self.lock lock];
        DUStorageVolume *volume = [self volumeForObject:object];
        if (volume != nil) {
            volume.filesystemType = nil;
            volume.displayName = NSLocalizedString(@"Untitled", nil);
            volume.mounted = NO;
            volume.mountPoint = nil;
            DUPartition *host = nil;
            if ([volume.parent isKindOfClass:[DUPartition class]]) {
                host = (DUPartition *)volume.parent;
                host.filesystemType = nil;
                host.partitionType = nil;
            }
            [self forgetMountsUnder:object];
        } else if ([object isKindOfClass:[DUStorageDevice class]]) {
            // Whole-device erase collapses the table into empty space.
            [self removeAllChildrenOf:object];
        }
        [self.lock unlock];

        [self simulateSteps:10
                    message:NSLocalizedString(@"Creating filesystem...", nil)
                   progress:progress];

        NSString *blankFstype = newFstype ?: @"ext4";
        [self.lock lock];
        if (volume != nil) {
            volume.filesystemType = blankFstype;
            volume.usedBytes = 0;
            volume.availableBytes = volume.capacityBytes;
            volume.capabilities.canMount = YES;
            volume.capabilities.canUnmount = NO;
            if ([volume.parent isKindOfClass:[DUPartition class]]) {
                DUPartition *host = (DUPartition *)volume.parent;
                host.filesystemType = blankFstype;
                host.partitionType = blankFstype;
            }
        } else if ([object isKindOfClass:[DUStorageDevice class]]) {
            [self installBlankVolumeWithFstype:blankFstype
                                     onDevice:(DUStorageDevice *)object];
        }
        [self.lock unlock];

        if (completion != NULL) {
            completion(nil);
        }
    }];
}

- (void)partitionDevice:(DUStorageObject *)device
                 withPlan:(DUPartitionPlan *)plan
                progress:(void (^)(double, NSString *))progress
              completion:(void (^)(NSError *))completion
{
    NSError *gate = nil;
    if (device == nil || plan == nil ||
        ![plan.diskIdentifier isEqualToString:device.identifier]) {
        gate = DUErrorMake(DUErrorInvalidArgument,
                           NSLocalizedString(@"The partition plan does not "
                                              @"match the selected device.",
                                              nil));
    } else {
        gate = [self gateForOperation:kDUOperationPartition onObject:device];
    }
    if (gate != nil) {
        if (completion != NULL) {
            completion(gate);
        }
        return;
    }

    NSArray<DUPartition *> *entries = plan.entries;
    [self spawnWork:^{
        NSUInteger total = entries.count;
        for (NSUInteger i = 0; i < total; i++) {
            [NSThread sleepForTimeInterval:kMockStepDelay];
            if (progress != NULL) {
                progress((double)(i + 1) / (double)total,
                         [NSString stringWithFormat:
                             NSLocalizedString(@"Creating partition %lu of %lu...",
                                               nil),
                             (unsigned long)(i + 1), (unsigned long)total]);
            }
        }

        [self.lock lock];
        DUStorageDevice *target = (DUStorageDevice *)device;
        [self removeAllChildrenOf:target];
        target.partitionScheme =
            [DUPartitionTableParser normalizeSchemeToken:plan.scheme];
        for (NSUInteger i = 0; i < total; i++) {
            DUPartition *entry = entries[i];
            NSString *identifier = [target.identifier
                stringByAppendingFormat:@"-part%lu", (unsigned long)(i + 1)];
            DUPartition *partition =
                [[DUPartition alloc] initWithIdentifier:identifier];
            partition.index = (NSInteger)(i + 1);
            partition.offsetBytes = entry.offsetBytes;
            partition.sizeBytes = entry.sizeBytes;
            partition.name = entry.name;
            partition.partitionType = entry.partitionType;
            partition.filesystemType = entry.filesystemType;
            partition.bootable = entry.bootable;
            partition.readOnly = entry.readOnly;
            partition.displayName = [NSString stringWithFormat:@"%@ (%@)",
                                        entry.name
                                            ?: NSLocalizedString(@"Untitled",
                                                                 nil),
                                        [DUParsing
                                            humanReadableSizeFromBytes:
                                                entry.sizeBytes]];
            partition.capabilities =
                [DUStorageCapabilities capabilitiesWithAll:NO];
            partition.capabilities.canVerify = YES;
            partition.capabilities.canRepair = YES;
            partition.capabilities.canErase = YES;

            if (entry.filesystemType != nil) {
                DUStorageVolume *volume = [[DUStorageVolume alloc]
                    initWithIdentifier:[identifier
                                           stringByReplacingOccurrencesOfString:
                                               @"-part"
                                                withString:@"-vol"]];
                volume.displayName =
                    entry.name ?: NSLocalizedString(@"Untitled", nil);
                volume.filesystemType = entry.filesystemType;
                volume.capacityBytes = entry.sizeBytes;
                volume.availableBytes = entry.sizeBytes;
                volume.fileCount = NSNotFound;
                volume.folderCount = NSNotFound;
                volume.capabilities =
                    [DUStorageCapabilities capabilitiesWithAll:NO];
                volume.capabilities.canVerify = YES;
                volume.capabilities.canRepair = YES;
                volume.capabilities.canErase = YES;
                volume.capabilities.canMount = YES;
                volume.capabilities.canRestore = YES;
                partition.volume = volume;
            }
            [target addChild:partition];
        }
        [self.lock unlock];

        if (completion != NULL) {
            completion(nil);
        }
    }];
}

#pragma mark - Mount management

- (void)mountObject:(DUStorageObject *)object
          completion:(void (^)(NSError *, NSString *))completion
{
    if (object == nil) {
        if (completion != NULL) {
            completion(DUErrorMake(DUErrorInvalidArgument,
                                   NSLocalizedString(@"No object selected.",
                                                     nil)), nil);
        }
        return;
    }

    if ([self isPoolObject:object]) {
        [self spawnWork:^{
            [self.lock lock];
            NSError *error = [self setMounted:YES poolObject:object];
            [self.lock unlock];
            if (completion != NULL) {
                completion(error, error == nil
                    ? [@"/media" stringByAppendingPathComponent:object.displayName]
                    : nil);
            }
        }];
        return;
    }

    // Mount state lives on the filesystem, so gate against the resolved
    // volume when the selection was a container row.
    DUStorageVolume *target = [self volumeForObject:object];
    DUStorageObject *gateObject = target ?: object;

    [self.lock lock];
    NSString *existing = [self mountStateForObject:object];
    BOOL allowed = existing != nil || gateObject.capabilities.canMount;
    [self.lock unlock];

    if (!allowed) {
        if (completion != NULL) {
            completion([self gateForOperation:kDUOperationMount
                                     onObject:gateObject], nil);
        }
        return;
    }

    [self spawnWork:^{
        [self.lock lock];
        NSString *mountPoint = [self mountStateForObject:object];
        if (mountPoint == nil) {
            mountPoint =
                [@"/Volumes/" stringByAppendingPathComponent:
                         target.displayName ?: NSLocalizedString(@"Untitled", nil)];
            [self setMountPoint:mountPoint forObjectTree:object];
        }
        [self.lock unlock];
        if (completion != NULL) {
            completion(nil, mountPoint);
        }
    }];
}

- (void)unmountObject:(DUStorageObject *)object
            completion:(void (^)(NSError *))completion
{
    if (object == nil) {
        if (completion != NULL) {
            completion(DUErrorMake(DUErrorInvalidArgument,
                                   NSLocalizedString(@"No object selected.",
                                                     nil)));
        }
        return;
    }

    if ([self isPoolObject:object]) {
        [self spawnWork:^{
            [self.lock lock];
            NSError *error = [self setMounted:NO poolObject:object];
            [self.lock unlock];
            if (completion != NULL) {
                completion(error);
            }
        }];
        return;
    }

    [self.lock lock];
    BOOL currentlyMounted = [self mountStateForObject:object] != nil;
    DUStorageVolume *target = [self volumeForObject:object];
    DUStorageObject *gateObject = target ?: object;
    BOOL allowed =
        currentlyMounted || gateObject.capabilities.canUnmount;
    [self.lock unlock];

    if (!allowed) {
        if (completion != NULL) {
            completion([self gateForOperation:kDUOperationUnmount
                                     onObject:gateObject]);
        }
        return;
    }

    [self spawnWork:^{
        [self.lock lock];
        [self clearMountStateForObjectTree:object];
        [self.lock unlock];
        if (completion != NULL) {
            completion(nil);
        }
    }];
}

- (void)ejectObject:(DUStorageObject *)object
          completion:(void (^)(NSError *))completion
{
    NSError *gate = [self gateForOperation:kDUOperationEject onObject:object];
    if (gate != nil) {
        if (completion != NULL) {
            completion(gate);
        }
        return;
    }

    [self spawnWork:^{
        [NSThread sleepForTimeInterval:kMockStepDelay];
        [self.lock lock];
        if ([self isPoolObject:object]) {
            NSError *error = [self setMounted:NO poolObject:object];
            [self.lock unlock];
            if (completion != NULL) {
                completion(error);
            }
            return;
        }
        DUStorageObject *root = object;
        while (root.parent != nil) {
            root = root.parent;
        }
        if (object.type == DUStorageObjectTypeOpticalMedia &&
            [root isKindOfClass:[DUStorageDevice class]]) {
            // Ejecting a disc empties the drive but keeps it connected;
            // restoreHierarchy puts the medium back on next refresh.
            [self removeAllChildrenOf:root];
            ((DUStorageDevice *)root).mediaPresent = NO;
            [self forgetMountsUnder:object];
        } else {
            [self forgetMountsUnder:root];
            [self.roots removeObjectIdenticalTo:root];
        }
        [self.lock unlock];
        if (completion != NULL) {
            completion(nil);
        }
    }];
}

#pragma mark - Restore

- (void)restoreFromSource:(DUStorageObject *)source
               destination:(DUStorageObject *)destination
                   options:(NSDictionary *)options
                  progress:(void (^)(double, NSString *))progress
                completion:(void (^)(NSError *))completion
{
    (void)options;
    NSError *gate = nil;
    if (source == nil || destination == nil) {
        gate = DUErrorMake(DUErrorInvalidArgument,
                           NSLocalizedString(@"A source and a destination are "
                                              @"required.",
                                              nil));
    } else if ([source.identifier isEqualToString:destination.identifier]) {
        gate = DUErrorMake(DUErrorInvalidArgument,
                           NSLocalizedString(@"The source and destination are "
                                              @"the same.",
                                              nil));
    } else {
        gate = [self gateForOperation:kDUOperationRestore
                             onObject:destination];
    }
    if (gate != nil) {
        if (completion != NULL) {
            completion(gate);
        }
        return;
    }

    [self spawnWork:^{
        [self simulateSteps:20
                    message:NSLocalizedString(@"Restoring...", nil)
                   progress:progress];
        // Nothing is copied; the simulation models duration and outcome only.
        if (completion != NULL) {
            completion(nil);
        }
    }];
}

#pragma mark - Tree and mount-state plumbing

- (void)removeAllChildrenOf:(DUStorageObject *)object
{
    for (DUStorageObject *child in [object.children copy]) {
        [object removeChild:child];
    }
}

// Fresh single-volume table after a whole-device erase.
- (void)installBlankVolumeWithFstype:(NSString *)fstype
                            onDevice:(DUStorageDevice *)device
{
    DUStorageVolume *volume = [[DUStorageVolume alloc]
        initWithIdentifier:[device.identifier stringByAppendingString:@"-vol1"]];
    volume.displayName = NSLocalizedString(@"Untitled", nil);
    volume.filesystemType = fstype;
    volume.capacityBytes = device.capacityBytes;
    volume.availableBytes = device.capacityBytes;
    volume.fileCount = NSNotFound;
    volume.folderCount = NSNotFound;
    volume.capabilities = [DUStorageCapabilities capabilitiesWithAll:NO];
    volume.capabilities.canVerify = YES;
    volume.capabilities.canRepair = YES;
    volume.capabilities.canErase = YES;
    volume.capabilities.canMount = YES;
    volume.capabilities.canRestore = YES;

    DUPartition *partition = [[DUPartition alloc]
        initWithIdentifier:[device.identifier stringByAppendingString:@"-part1"]];
    partition.index = 1;
    partition.sizeBytes = device.capacityBytes;
    partition.name = volume.displayName;
    partition.partitionType = fstype;
    partition.filesystemType = fstype;
    partition.displayName =
        [NSString stringWithFormat:@"%@ (%@)", volume.displayName,
             [DUParsing humanReadableSizeFromBytes:device.capacityBytes]];
    partition.capabilities = [DUStorageCapabilities capabilitiesWithAll:NO];
    partition.capabilities.canVerify = YES;
    partition.capabilities.canRepair = YES;
    partition.capabilities.canErase = YES;
    partition.volume = volume;
    [device addChild:partition];
}

- (DUStorageVolume *)volumeForObject:(DUStorageObject *)object
{
    if (object == nil) {
        return nil;
    }
    if ([object isKindOfClass:[DUStorageVolume class]]) {
        return (DUStorageVolume *)object;
    }
    if ([object isKindOfClass:[DUPartition class]] &&
        ((DUPartition *)object).volume != nil) {
        return ((DUPartition *)object).volume;
    }
    if ([object isKindOfClass:[DUDiskImage class]] &&
        ((DUDiskImage *)object).backingVolume != nil) {
        return ((DUDiskImage *)object).backingVolume;
    }
    return nil;
}

// Mount point for either a bare volume or any container owning one; nil
// while unmounted.
- (NSString *)mountStateForObject:(DUStorageObject *)object
{
    NSString *point = self.mountPoints[object.identifier];
    if (point != nil) {
        return point;
    }
    DUStorageVolume *inner = [self volumeForObject:object];
    return inner != nil ? self.mountPoints[inner.identifier] : nil;
}

- (void)setMountPoint:(NSString *)point forObjectTree:(DUStorageObject *)object
{
    DUStorageVolume *volume = [self volumeForObject:object];
    NSString *identifier =
        volume != nil ? volume.identifier : object.identifier;
    self.mountPoints[identifier] = point;
    [self applyMountPropsToObjectTree:object];
}

- (void)clearMountStateForObjectTree:(DUStorageObject *)object
{
    [self.mountPoints removeObjectForKey:object.identifier];
    DUStorageVolume *volume = [self volumeForObject:object];
    if (volume != nil) {
        [self.mountPoints removeObjectForKey:volume.identifier];
    }
    [self applyMountPropsToObjectTree:object];
}

// Mirrors the authoritative mount map onto the convenience model properties
// so information panels render without asking the backend again.
- (void)applyMountPropsToObjectTree:(DUStorageObject *)object
{
    DUStorageVolume *volume = [self volumeForObject:object];
    if (volume == nil) {
        return;
    }
    NSString *point = self.mountPoints[volume.identifier];
    volume.mounted = point != nil;
    volume.mountPoint = point;
    volume.capabilities.canMount = point == nil;
    volume.capabilities.canUnmount = point != nil;
}

- (void)forgetMountsUnder:(DUStorageObject *)object
{
    for (DUStorageObject *item in [object flattenObjects]) {
        [self.mountPoints removeObjectForKey:item.identifier];
    }
}

#pragma mark - Image creation

// Simulated device imaging: short stepped progress, no file is written so
// the mock stays safe on any machine.
- (void)createImageFromObject:(DUStorageObject *)object
                      options:(NSDictionary *)options
                     progress:(void (^)(double, NSString *))progress
                   completion:(void (^)(NSError *))completion
{
    NSThread *worker = [[NSThread alloc]
        initWithBlock:^{
            @autoreleasepool {
                NSString *path = options[@"path"];
                if (path.length == 0) {
                    completion(DUErrorMake(DUErrorInvalidArgument,
                                           NSLocalizedString(
                                               @"Missing image parameters.",
                                               nil)));
                    return;
                }
                BOOL (^cancelCheck)(void) = options[@"duCancelCheck"];
                for (int step = 0; step <= 10; step++) {
                    if (cancelCheck != nil && cancelCheck()) {
                        completion(DUErrorMake(DUErrorCancelled,
                                               NSLocalizedString(
                                                   @"Cancelled.", nil)));
                        return;
                    }
                    [NSThread sleepForTimeInterval:0.05];
                    progress(step / 10.0,
                             NSLocalizedString(@"Copying device data...",
                                               nil));
                }
                progress(1.0, NSLocalizedString(
                                  @"Image created successfully.", nil));
                completion(nil);
            }
        }];
    worker.name = @"DU-mock-imaging";
    [worker start];
}

- (NSArray<NSDictionary *> *)imageCreationFormats
{
    /* The mock simulates a system with qemu-img installed, so the
     * conversion targets match what the caps advertise. */
    return @[
        @{ kDUFormatIdentifierKey : @"raw",
           kDUFormatDisplayNameKey :
               NSLocalizedString(@"Raw disk image (.img)", nil) },
        @{ kDUFormatIdentifierKey : @"gz",
           kDUFormatDisplayNameKey :
               NSLocalizedString(@"Gzipped raw image (.img.gz)", nil) },
        @{ kDUFormatIdentifierKey : @"qcow2",
           kDUFormatDisplayNameKey :
               NSLocalizedString(@"QEMU copy-on-write (.qcow2)", nil) },
        @{ kDUFormatIdentifierKey : @"vdi",
           kDUFormatDisplayNameKey :
               NSLocalizedString(@"VirtualBox disk image (.vdi)", nil) },
    ];
}

#pragma mark - Image conversion, resizing, burning (simulated)

- (DUDiskImage *)imageForObject:(DUStorageObject *)object
{
    for (DUStorageObject *root in self.roots) {
        if ([root isKindOfClass:[DUDiskImage class]] &&
            [root.identifier isEqualToString:object.identifier]) {
            return (DUDiskImage *)root;
        }
    }
    return nil;
}

- (void)convertImage:(DUStorageObject *)image
             options:(NSDictionary *)options
            progress:(void (^)(double, NSString *))progress
          completion:(void (^)(NSError *))completion
{
    NSString *format = options[@"format"];
    if (format.length == 0) {
        completion(DUErrorMake(DUErrorInvalidArgument,
                               NSLocalizedString(
                                   @"Missing image parameters.", nil)));
        return;
    }
    [self spawnWork:^{
        [self simulateSteps:8
                    message:NSLocalizedString(@"Converting image...", nil)
                   progress:progress];
        [self.lock lock];
        DUDiskImage *mockImage = [self imageForObject:image];
        if (mockImage != nil) {
            mockImage.format = format;
            mockImage.compressed = ![format isEqualToString:@"raw"];
        }
        [self.lock unlock];
        progress(1.0,
                 NSLocalizedString(@"Image converted successfully.", nil));
        completion(nil);
    }];
}

- (void)resizeImage:(DUStorageObject *)image
             options:(NSDictionary *)options
            progress:(void (^)(double, NSString *))progress
          completion:(void (^)(NSError *))completion
{
    NSNumber *delta = options[@"deltaBytes"];
    if (delta == nil) {
        completion(DUErrorMake(DUErrorInvalidArgument,
                               NSLocalizedString(
                                   @"Missing image parameters.", nil)));
        return;
    }
    [self spawnWork:^{
        [self simulateSteps:5
                    message:NSLocalizedString(@"Resizing image...", nil)
                   progress:progress];
        [self.lock lock];
        DUDiskImage *mockImage = [self imageForObject:image];
        if (mockImage != nil) {
            unsigned long long newSize =
                MAX(kMiB, mockImage.sizeBytes + delta.longLongValue);
            mockImage.sizeBytes = newSize;
            if (mockImage.backingVolume != nil) {
                mockImage.backingVolume.capacityBytes = newSize;
                mockImage.backingVolume.availableBytes =
                    newSize - mockImage.backingVolume.usedBytes;
            }
        }
        [self.lock unlock];
        progress(1.0,
                 NSLocalizedString(@"Image resized successfully.", nil));
        completion(nil);
    }];
}

- (void)burnImage:(DUStorageObject *)image
         toObject:(DUStorageObject *)opticalDrive
         progress:(void (^)(double, NSString *))progress
        completion:(void (^)(NSError *))completion
{
    [self spawnWork:^{
        [self simulateSteps:20
                    message:NSLocalizedString(@"Burning image...", nil)
                   progress:progress];
        [self.lock lock];
        for (DUStorageObject *root in self.roots) {
            if (![root isKindOfClass:[DUStorageDevice class]] ||
                !((DUStorageDevice *)root).optical) {
                continue;
            }
            if (![root.identifier isEqualToString:opticalDrive.identifier]) {
                continue;
            }
            for (DUStorageObject *child in root.children) {
                DUOpticalMedia *media = (DUOpticalMedia *)child;
                if (![media isKindOfClass:[DUOpticalMedia class]]) {
                    continue;
                }
                media.displayName =
                    [NSString stringWithFormat:
                         NSLocalizedString(@"Burned: %@",
                                           @"optical disc label"),
                         image.displayName ?: @"image"];
            }
        }
        [self.lock unlock];
        progress(1.0,
                 NSLocalizedString(@"Image burned successfully.", nil));
        completion(nil);
    }];
}

@end

#pragma mark - ZFS pools (mock state)

static NSString *const kMockPassword = @"password";
// A pool check takes long enough to watch the progress and to press Stop.
static const NSUInteger kMockCheckSteps = 50;
static const NSTimeInterval kMockCheckStepDelay = 0.1;

// Mutable state of one volume; the model objects handed out are rebuilt from
// it on every discovery, as the real tools' output would be.
@interface DUMockVolume : NSObject
@property (nonatomic) NSUInteger serial;
@property (nonatomic, copy) NSString *path;         // below the pool: "Photos/2024"
@property (nonatomic) unsigned long long ownBytes;
@property (nonatomic) unsigned long long quotaBytes;
@property (nonatomic) unsigned long long reserveBytes;
@property (nonatomic) BOOL compressed;
@property (nonatomic) BOOL virtualDisk;
@property (nonatomic, copy) NSString *password;     // nil = not encrypted
@property (nonatomic) BOOL locked;
@property (nonatomic) BOOL mounted;
@property (nonatomic, copy) NSString *origin;
@property (nonatomic, strong) NSMutableArray<DUZFSSnapshot *> *snapshots; // oldest first
@end
@implementation DUMockVolume
- (instancetype)init
{
    if ((self = [super init]) != nil) {
        _snapshots = [NSMutableArray array];
        _compressed = YES;
    }
    return self;
}
@end

@interface DUMockPool : NSObject
@property (nonatomic) NSUInteger serial;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) BOOL imported;
@property (nonatomic, strong) NSMutableArray<DUZFSDisk *> *disks;
@property (nonatomic, strong) NSMutableArray<DUMockVolume *> *volumes;
@property (nonatomic, strong) NSDate *checkedDate;
@end
@implementation DUMockPool
- (instancetype)init
{
    if ((self = [super init]) != nil) {
        _imported = YES;
        _disks = [NSMutableArray array];
        _volumes = [NSMutableArray array];
    }
    return self;
}
@end

static DUZFSDisk *MockLeaf(NSString *devicePath, DUZFSHealth health)
{
    DUZFSDisk *disk = [[DUZFSDisk alloc] init];
    disk.token = devicePath;
    disk.kind = @"disk";
    disk.devicePath = devicePath;
    disk.health = health;
    disk.stateWord = @"ONLINE";
    return disk;
}

static DUZFSDisk *MockGroup(NSString *kind, NSString *token,
                            NSArray<DUZFSDisk *> *children)
{
    DUZFSDisk *group = [[DUZFSDisk alloc] init];
    group.token = token;
    group.kind = kind;
    group.health = DUZFSHealthOnline;
    group.stateWord = @"ONLINE";
    group.children = children;
    for (DUZFSDisk *child in children) {
        child.parent = group;
    }
    return group;
}

static DUZFSDisk *MockCopyDisk(DUZFSDisk *source)
{
    DUZFSDisk *copy = [[DUZFSDisk alloc] init];
    copy.token = source.token;
    copy.kind = source.kind;
    copy.devicePath = source.devicePath;
    copy.health = source.health;
    copy.stateWord = source.stateWord;
    copy.readErrors = source.readErrors;
    copy.writeErrors = source.writeErrors;
    copy.checksumErrors = source.checksumErrors;
    copy.note = source.note;
    NSMutableArray<DUZFSDisk *> *children = [NSMutableArray array];
    for (DUZFSDisk *child in source.children) {
        DUZFSDisk *childCopy = MockCopyDisk(child);
        childCopy.parent = copy;
        [children addObject:childCopy];
    }
    copy.children = children;
    return copy;
}

static NSError *MockError(DUStorageErrorCode code, NSString *message)
{
    return DUErrorMake(code, message);
}

@implementation DUMockStorageBackend (ZFS)

#pragma mark - Pool hierarchy

- (void)restorePools
{
    self.pools = [NSMutableArray array];
    self.nextSerial = 1;

    DUMockPool *archive = [self newPoolNamed:@"Archive"];
    [archive.disks addObject:
        MockGroup(@"mirror", @"mirror-0",
                  @[ MockLeaf([self mockPathForDisk:@"archive1"], DUZFSHealthOnline),
                     MockLeaf([self mockPathForDisk:@"archive2"], DUZFSHealthOnline) ])];
    archive.disks[0].children[1].checksumErrors = 3;
    archive.checkedDate = [NSDate dateWithTimeIntervalSinceNow:-60 * 24 * 3600.0];
    DUMockVolume *photos = [self addMockVolume:@"Photos" toPool:archive own:120 * kGiB];
    [self addMockVolume:@"Photos/2024" toPool:archive own:40 * kGiB];
    DUMockVolume *music = [self addMockVolume:@"Music" toPool:archive own:60 * kGiB];
    music.quotaBytes = 200 * kGiB;
    DUMockVolume *secrets = [self addMockVolume:@"Secrets" toPool:archive own:2 * kGiB];
    secrets.password = kMockPassword;
    secrets.locked = YES;
    secrets.mounted = NO;
    DUMockVolume *disk = [self addMockVolume:@"Virtual" toPool:archive own:16 * kGiB];
    disk.virtualDisk = YES;
    disk.mounted = NO;
    disk.reserveBytes = 32 * kGiB;
    NSArray<NSString *> *names = @[ @"before-trip", @"2026-11-01 09.00",
                                    @"2026-12-01 09.00", @"2026-12-24 18.30",
                                    @"2027-01-01 10.15" ];
    for (NSUInteger i = 0; i < names.count; i++) {
        DUZFSSnapshot *snapshot = [self snapshotNamed:names[i]
                                             ofVolume:photos
                                               inPool:archive];
        snapshot.creationDate = [NSDate dateWithTimeIntervalSinceNow:
            -(double)(names.count - i) * 20 * 24 * 3600.0];
        snapshot.uniqueBytes = (i + 1) * 900 * kMiB;
        snapshot.holdCount = i == 0 ? 1 : 0;
        [photos.snapshots addObject:snapshot];
    }

    DUMockPool *backup = [self newPoolNamed:@"Backup"];
    backup.imported = NO;
    [backup.disks addObject:MockLeaf([self mockPathForDisk:@"backup"], DUZFSHealthOnline)];

    DUMockPool *media = [self newPoolNamed:@"Media"];
    DUZFSDisk *missing = MockLeaf([self mockPathForDisk:@"media3"], DUZFSHealthFaulted);
    missing.stateWord = @"UNAVAIL";
    missing.token = @"1234567890123456789";
    missing.note = [@"was " stringByAppendingString:missing.devicePath];
    missing.devicePath = nil;
    [media.disks addObject:
        MockGroup(@"raidz1", @"raidz1-0",
                  @[ MockLeaf([self mockPathForDisk:@"media1"], DUZFSHealthOnline),
                     MockLeaf([self mockPathForDisk:@"media2"], DUZFSHealthOnline),
                     missing ])];
    [self addMockVolume:@"Movies" toPool:media own:900 * kGiB];
}

- (DUMockPool *)newPoolNamed:(NSString *)name
{
    DUMockPool *pool = [[DUMockPool alloc] init];
    pool.name = name;
    pool.serial = self.nextSerial++;
    [self.pools addObject:pool];
    return pool;
}

- (DUMockVolume *)addMockVolume:(NSString *)path
                         toPool:(DUMockPool *)pool
                            own:(unsigned long long)bytes
{
    DUMockVolume *volume = [[DUMockVolume alloc] init];
    volume.serial = self.nextSerial++;
    volume.path = path;
    volume.ownBytes = bytes;
    volume.mounted = YES;
    [pool.volumes addObject:volume];
    return volume;
}

- (DUZFSSnapshot *)snapshotNamed:(NSString *)name
                        ofVolume:(DUMockVolume *)volume
                          inPool:(DUMockPool *)pool
{
    DUZFSSnapshot *snapshot = [[DUZFSSnapshot alloc] init];
    snapshot.name = name;
    snapshot.fullName = [NSString stringWithFormat:@"%@/%@@%@", pool.name,
                                  volume.path, name];
    snapshot.creationDate = [NSDate date];
    snapshot.referencedBytes = volume.ownBytes;
    snapshot.clones = @[];
    return snapshot;
}

- (NSString *)mockPathForDisk:(NSString *)name
{
    return [@"/dev/mock/mock-disk-" stringByAppendingString:name];
}

// The disks the pools live on, and blank ones to make new pools of.
- (NSArray<DUStorageDevice *> *)poolDisks
{
    NSArray<NSArray *> *disks = @[
        @[ @"archive1", @"Archive Disk 1", @1024 ], @[ @"archive2", @"Archive Disk 2", @1024 ],
        @[ @"media1", @"Media Disk 1", @2000 ], @[ @"media2", @"Media Disk 2", @2000 ],
        @[ @"backup", @"Backup Disk", @2000 ], @[ @"free1", @"Spare Disk 1", @500 ],
        @[ @"free2", @"Spare Disk 2", @500 ], @[ @"free3", @"Spare Disk 3", @1024 ],
    ];
    NSMutableArray<DUStorageDevice *> *devices = [NSMutableArray array];
    for (NSArray *entry in disks) {
        DUStorageDevice *device =
            [self deviceWithIdentifier:[@"mock-disk-" stringByAppendingString:entry[0]]
                                  name:entry[1]
                              capacity:[entry[2] unsignedLongLongValue] * kGiB
                                scheme:nil
                            connection:@"USB"
                              internal:NO
                             removable:YES
                             ejectable:YES
                               optical:NO];
        [devices addObject:device];
    }
    return devices;
}

- (unsigned long long)sizeOfDiskPath:(NSString *)path
{
    for (DUStorageObject *root in self.roots) {
        for (DUStorageObject *object in [root flattenObjects]) {
            if ([object isKindOfClass:[DUStorageDevice class]] &&
                [((DUStorageDevice *)object).devicePath isEqualToString:path]) {
                return ((DUStorageDevice *)object).capacityBytes;
            }
            if ([object isKindOfClass:[DUPartition class]] &&
                [object.backendPath isEqualToString:path]) {
                return ((DUPartition *)object).sizeBytes;
            }
        }
    }
    // A disk that is gone keeps the size of its neighbors.
    return 2000 * kGiB;
}

- (BOOL)isDataSet:(DUZFSDisk *)disk
{
    return ![disk.kind isEqualToString:@"spares"];
}

- (unsigned long long)capacityOfPool:(DUMockPool *)pool
{
    unsigned long long capacity = 0;
    for (DUZFSDisk *top in pool.disks) {
        if (![self isDataSet:top]) {
            continue;
        }
        NSArray<DUZFSDisk *> *leaves = [top isGroup] ? top.children : @[ top ];
        NSMutableArray<NSNumber *> *sizes = [NSMutableArray array];
        for (DUZFSDisk *leaf in leaves) {
            [sizes addObject:@([self sizeOfDiskPath:leaf.devicePath])];
        }
        NSString *layout = [top isGroup] ? top.kind : kDUZFSLayoutStripe;
        capacity += [DUZFSAction usableBytesForLayout:layout diskSizes:sizes];
    }
    return capacity;
}

- (DUZFSHealth)healthOfPool:(DUMockPool *)pool
{
    for (DUZFSDisk *top in pool.disks) {
        if (![self isDataSet:top]) {
            continue;
        }
        for (DUZFSDisk *leaf in [top isGroup] ? top.children : @[ top ]) {
            if (leaf.health != DUZFSHealthOnline) {
                return DUZFSHealthDegraded;
            }
        }
    }
    return DUZFSHealthOnline;
}

- (unsigned long long)usedBytesOfVolume:(DUMockVolume *)volume inPool:(DUMockPool *)pool
{
    unsigned long long used = 0;
    for (DUMockVolume *other in pool.volumes) {
        if (other == volume ||
            [other.path hasPrefix:[volume.path stringByAppendingString:@"/"]]) {
            used += other.ownBytes;
            for (DUZFSSnapshot *snapshot in other.snapshots) {
                used += snapshot.uniqueBytes;
            }
        }
    }
    return used;
}

- (unsigned long long)availableBytesOfPool:(DUMockPool *)pool
{
    unsigned long long taken = 0;
    for (DUMockVolume *volume in pool.volumes) {
        if ([volume.path rangeOfString:@"/"].location == NSNotFound) {
            taken += MAX([self usedBytesOfVolume:volume inPool:pool],
                         volume.reserveBytes);
        }
    }
    unsigned long long capacity = [self capacityOfPool:pool];
    return capacity > taken ? capacity - taken : 0;
}

- (DUZFSPool *)modelForPool:(DUMockPool *)pool
{
    DUZFSPool *model = [[DUZFSPool alloc] initWithIdentifier:
        [NSString stringWithFormat:@"mock-zfs-pool-%lu", (unsigned long)pool.serial]];
    model.poolName = pool.name;
    model.displayName = pool.name;
    model.guid = [NSString stringWithFormat:@"%lu", (unsigned long)pool.serial];
    model.imported = pool.imported;
    model.health = [self healthOfPool:pool];
    model.capacityBytes = [self capacityOfPool:pool];
    model.availableBytes = [self availableBytesOfPool:pool];
    model.usedBytes = model.capacityBytes - model.availableBytes;
    NSMutableArray<DUZFSDisk *> *disks = [NSMutableArray array];
    for (DUZFSDisk *disk in pool.disks) {
        [disks addObject:MockCopyDisk(disk)];
    }
    model.disks = disks;
    DUZFSScan *scan = [[DUZFSScan alloc] init];
    scan.finishedDate = pool.checkedDate;
    scan.finished = [pool.checkedDate description];
    scan.repaired = @"0B";
    model.scan = scan;
    model.damagedFiles = @[];
    DUStorageCapabilities *caps = [DUStorageCapabilities capabilitiesWithAll:NO];
    caps.canVerify = pool.imported;
    caps.canRepair = pool.imported;
    caps.canRestore = pool.imported;
    caps.canEject = pool.imported;
    caps.canMount = !pool.imported;
    model.capabilities = caps;

    if (pool.imported) {
        NSMutableDictionary<NSString *, DUZFSVolume *> *byPath = [NSMutableDictionary dictionary];
        NSArray<DUMockVolume *> *ordered = [pool.volumes sortedArrayUsingComparator:
            ^NSComparisonResult(DUMockVolume *a, DUMockVolume *b) {
                return [a.path compare:b.path];
            }];
        for (DUMockVolume *volume in ordered) {
            DUZFSVolume *child = [self modelForVolume:volume inPool:pool
                                             poolModel:model];
            byPath[volume.path] = child;
            NSString *parentPath = volume.path.stringByDeletingLastPathComponent;
            DUStorageObject *parent = parentPath.length > 0 ? byPath[parentPath] : model;
            [parent ?: model addChild:child];
        }
    }
    return model;
}

- (DUZFSVolume *)modelForVolume:(DUMockVolume *)volume
                         inPool:(DUMockPool *)pool
                      poolModel:(DUZFSPool *)poolModel
{
    DUZFSVolume *model = [[DUZFSVolume alloc] initWithIdentifier:
        [NSString stringWithFormat:@"mock-zfs-vol-%lu", (unsigned long)volume.serial]];
    model.displayName = volume.path.lastPathComponent;
    model.filesystemType = volume.virtualDisk ? nil : kDUZFSFormat;
    model.datasetName = [pool.name stringByAppendingPathComponent:volume.path];
    model.poolName = pool.name;
    model.virtualDisk = volume.virtualDisk;
    model.encrypted = volume.password != nil;
    model.locked = volume.locked;
    model.encryptionRoot = volume.password != nil ? model.datasetName : nil;
    model.usesPassword = volume.password != nil;
    model.compressed = volume.compressed;
    model.compressionRatio = volume.compressed ? 1.3 : 1.0;
    model.quotaBytes = volume.quotaBytes;
    model.reserveBytes = volume.reserveBytes;
    model.ownBytes = volume.ownBytes;
    unsigned long long snapshots = 0;
    for (DUZFSSnapshot *snapshot in volume.snapshots) {
        snapshots += snapshot.uniqueBytes;
    }
    model.snapshotBytes = snapshots;
    model.usedBytes = [self usedBytesOfVolume:volume inPool:pool];
    unsigned long long available = poolModel.availableBytes;
    if (volume.quotaBytes > 0) {
        unsigned long long left = volume.quotaBytes > model.usedBytes
            ? volume.quotaBytes - model.usedBytes : 0;
        available = MIN(available, left);
    }
    model.availableBytes = available;
    model.capacityBytes = volume.quotaBytes > 0 ? volume.quotaBytes
                                                : model.usedBytes + available;
    model.mounted = volume.mounted && !volume.locked;
    model.mountPoint = model.mounted
        ? [@"/media" stringByAppendingPathComponent:volume.path] : nil;
    model.origin = volume.origin;
    DUStorageCapabilities *caps = [DUStorageCapabilities capabilitiesWithAll:NO];
    caps.canErase = YES;
    caps.canRestore = YES;
    caps.canMount = !model.mounted && !volume.virtualDisk && !volume.locked;
    caps.canUnmount = model.mounted;
    model.capabilities = caps;
    return model;
}

#pragma mark - Finding what a command means

// Commands carry model objects of an earlier discovery, so look the state up
// by name.
- (DUMockPool *)mockPoolOf:(DUStorageObject *)object
{
    DUZFSPool *pool = [DUZFSPool poolOfObject:object];
    for (DUMockPool *candidate in self.pools) {
        if ([candidate.name isEqualToString:pool.poolName] ||
            [pool.guid isEqualToString:
                [NSString stringWithFormat:@"%lu", (unsigned long)candidate.serial]]) {
            return candidate;
        }
    }
    return nil;
}

- (DUMockVolume *)mockVolumeOf:(DUStorageObject *)object inPool:(DUMockPool *)pool
{
    for (DUMockVolume *volume in pool.volumes) {
        if ([object.identifier isEqualToString:
                [NSString stringWithFormat:@"mock-zfs-vol-%lu",
                          (unsigned long)volume.serial]]) {
            return volume;
        }
    }
    return nil;
}

- (DUZFSDisk *)mockDiskWithToken:(NSString *)token in:(NSArray<DUZFSDisk *> *)disks
{
    for (DUZFSDisk *disk in disks) {
        if ([disk.token isEqualToString:token]) {
            return disk;
        }
        DUZFSDisk *found = [self mockDiskWithToken:token in:disk.children];
        if (found != nil) {
            return found;
        }
    }
    return nil;
}

- (NSString *)devicePathOfObject:(DUStorageObject *)object
{
    if ([object isKindOfClass:[DUStorageDevice class]]) {
        return ((DUStorageDevice *)object).devicePath;
    }
    return object.backendPath;
}

- (NSMutableSet<NSString *> *)devicePathsOfImportedPools
{
    NSMutableSet<NSString *> *paths = [NSMutableSet set];
    for (DUMockPool *pool in self.pools) {
        if (!pool.imported) {
            continue;
        }
        NSMutableArray<DUZFSDisk *> *work = [pool.disks mutableCopy];
        while (work.count > 0) {
            DUZFSDisk *disk = work.lastObject;
            [work removeLastObject];
            [work addObjectsFromArray:disk.children];
            if (disk.devicePath != nil) {
                [paths addObject:disk.devicePath];
            }
        }
    }
    return paths;
}

#pragma mark - DUZFSManaging

- (BOOL)zfsAvailable
{
    return self.offersPools && !self.isDegraded;
}

- (NSArray<DUZFSSnapshot *> *)snapshotsOfVolume:(DUZFSVolume *)volume
                                          error:(NSError **)error
{
    [self.lock lock];
    DUMockPool *pool = [self mockPoolOf:volume];
    DUMockVolume *record = [self mockVolumeOf:volume inPool:pool];
    NSArray<DUZFSSnapshot *> *result = [record.snapshots copy];
    [self.lock unlock];
    if (record == nil && error != NULL) {
        *error = MockError(DUErrorDeviceNotFound,
                           NSLocalizedString(@"The volume no longer exists.", nil));
    }
    return result;
}

- (NSString *)folderOfSnapshot:(DUZFSSnapshot *)snapshot of:(DUZFSVolume *)volume
{
    return volume.mountPoint == nil
        ? nil
        : [volume.mountPoint stringByAppendingPathComponent:
               [@".zfs/snapshot" stringByAppendingPathComponent:snapshot.name]];
}

- (NSArray<DUStorageObject *> *)usableDevicesIn:(NSArray<DUStorageObject *> *)roots
{
    const unsigned long long minimum = 64 * kMiB;
    [self.lock lock];
    NSSet<NSString *> *taken = [self devicePathsOfImportedPools];
    [self.lock unlock];
    NSMutableArray<DUStorageObject *> *usable = [NSMutableArray array];
    for (DUStorageObject *root in roots) {
        if (![root isKindOfClass:[DUStorageDevice class]]) {
            continue;
        }
        DUStorageDevice *device = (DUStorageDevice *)root;
        if (device.optical || device.readOnly || device.capacityBytes < minimum ||
            [taken containsObject:device.devicePath ?: @""]) {
            continue;
        }
        BOOL mounted = NO;
        for (DUStorageObject *object in [device flattenObjects]) {
            // A partition holds its volume without being its parent.
            if ([self volumeForObject:object].mounted) {
                mounted = YES;
            }
        }
        if (!mounted) {
            [usable addObject:device];
        }
        for (DUStorageObject *child in device.children) {
            if (![child isKindOfClass:[DUPartition class]]) {
                continue;
            }
            DUPartition *partition = (DUPartition *)child;
            if (!partition.readOnly && partition.sizeBytes >= minimum &&
                !partition.volume.mounted &&
                ![taken containsObject:partition.backendPath ?: @""]) {
                [usable addObject:partition];
            }
        }
    }
    return usable;
}

- (void)performAction:(DUZFSAction *)action
             progress:(void (^)(double, NSString *))progress
           completion:(void (^)(NSError *))completion
{
    [self spawnWork:^{
        if (progress != NULL) {
            progress(0.1, action.title);
        }
        [NSThread sleepForTimeInterval:kMockStepDelay];
        NSError *error = nil;
        [self.lock lock];
        if (action.cancelCheck != nil && action.cancelCheck()) {
            error = MockError(DUErrorCancelled, NSLocalizedString(@"Cancelled.", nil));
        } else {
            error = [self applyZFSAction:action];
        }
        [self.lock unlock];
        if (progress != NULL) {
            progress(1.0, action.title);
        }
        if (completion != NULL) {
            completion(error);
        }
    }];
}

#pragma mark - Carrying out commands

- (NSError *)usabilityOfDevices:(NSArray<DUStorageObject *> *)devices
{
    NSMutableSet<NSString *> *usable = [NSMutableSet set];
    for (DUStorageObject *object in [self usableDevicesIn:self.roots]) {
        [usable addObject:object.identifier];
    }
    for (DUStorageObject *device in devices) {
        if (![usable containsObject:device.identifier]) {
            return MockError(DUErrorDeviceBusy,
                [NSString stringWithFormat:NSLocalizedString(
                    @"\"%@\" is in use.", nil), device.displayName]);
        }
    }
    if (devices.count == 0) {
        return MockError(DUErrorInvalidArgument,
                         NSLocalizedString(@"No disk was chosen.", nil));
    }
    return nil;
}

- (NSError *)noRoom
{
    return MockError(DUErrorInvalidArgument,
                     NSLocalizedString(@"There is not enough free space.", nil));
}

- (NSError *)noSuchItem
{
    return MockError(DUErrorDeviceNotFound,
                     NSLocalizedString(@"That item no longer exists.", nil));
}

- (NSError *)duplicateName:(NSString *)name
{
    return MockError(DUErrorInvalidArgument,
        [NSString stringWithFormat:NSLocalizedString(
            @"The name \"%@\" is already used.", nil), name]);
}

- (NSError *)applyZFSAction:(DUZFSAction *)action
{
    if (action.kind == DUZFSActionCreatePool) {
        return [self createMockPool:action];
    }
    DUMockPool *pool = [self mockPoolOf:action.target];
    if (pool == nil) {
        return [self noSuchItem];
    }
    DUMockVolume *volume = [self mockVolumeOf:action.target inPool:pool];
    switch (action.kind) {
    case DUZFSActionCreatePool:
        return nil;
    case DUZFSActionDeletePool:
        [self.pools removeObject:pool];
        return nil;
    case DUZFSActionAddVolume:
        return [self addVolume:action toPool:pool parent:volume];
    case DUZFSActionAddSpace:
        return [self addSpace:action toPool:pool];
    case DUZFSActionAddSpare:
        return [self addSpare:action toPool:pool];
    case DUZFSActionMirrorDisk:
    case DUZFSActionReplaceDisk:
    case DUZFSActionRemoveDisk:
    case DUZFSActionTurnDiskOff:
    case DUZFSActionTurnDiskOn:
        return [self changeDisk:action inPool:pool];
    default:
        break;
    }
    if (volume == nil) {
        return [self noSuchItem];
    }
    return [self applyVolumeAction:action volume:volume pool:pool];
}

- (NSError *)createMockPool:(DUZFSAction *)action
{
    NSString *problem = [DUZFSAction problemWithName:action.name forPool:YES];
    if (problem != nil) {
        return MockError(DUErrorInvalidArgument, problem);
    }
    for (DUMockPool *pool in self.pools) {
        if ([pool.name isEqualToString:action.name]) {
            return [self duplicateName:action.name];
        }
    }
    NSError *unusable = [self usabilityOfDevices:action.devices];
    if (unusable != nil) {
        return unusable;
    }
    if (action.devices.count < [DUZFSAction minimumDisksForLayout:action.layout]) {
        return MockError(DUErrorInvalidArgument,
                         NSLocalizedString(@"There are not enough disks.", nil));
    }
    DUMockPool *pool = [self newPoolNamed:action.name];
    NSMutableArray<DUZFSDisk *> *leaves = [NSMutableArray array];
    for (DUStorageObject *device in action.devices) {
        [leaves addObject:MockLeaf([self devicePathOfObject:device], DUZFSHealthOnline)];
        [self removeAllChildrenOf:device];
    }
    if ([action.layout isEqualToString:kDUZFSLayoutStripe]) {
        [pool.disks addObjectsFromArray:leaves];
    } else {
        [pool.disks addObject:MockGroup(action.layout,
            [action.layout stringByAppendingString:@"-0"], leaves)];
    }
    DUMockVolume *volume = [self addMockVolume:action.name toPool:pool own:0];
    volume.password = action.password;
    return nil;
}

- (NSError *)addVolume:(DUZFSAction *)action
                toPool:(DUMockPool *)pool
                parent:(DUMockVolume *)parent
{
    NSString *problem = [DUZFSAction problemWithName:action.name forPool:NO];
    if (problem != nil) {
        return MockError(DUErrorInvalidArgument, problem);
    }
    NSString *path = parent != nil
        ? [parent.path stringByAppendingPathComponent:action.name] : action.name;
    for (DUMockVolume *other in pool.volumes) {
        if ([other.path isEqualToString:path]) {
            return [self duplicateName:action.name];
        }
    }
    if (action.reserveBytes > [self availableBytesOfPool:pool] ||
        (action.quotaBytes > 0 && action.reserveBytes > action.quotaBytes)) {
        return [self noRoom];
    }
    DUMockVolume *volume = [self addMockVolume:path toPool:pool own:0];
    volume.quotaBytes = action.quotaBytes;
    volume.reserveBytes = action.reserveBytes;
    volume.compressed = action.compressed;
    volume.password = action.password;
    return nil;
}

- (NSError *)applyVolumeAction:(DUZFSAction *)action
                        volume:(DUMockVolume *)volume
                          pool:(DUMockPool *)pool
{
    switch (action.kind) {
    case DUZFSActionDeleteVolume:
        return [self deleteVolume:volume fromPool:pool];
    case DUZFSActionChangeVolume:
        return [self changeVolume:volume inPool:pool action:action];
    case DUZFSActionUnlockVolume:
        if (![action.password isEqualToString:volume.password]) {
            return MockError(DUErrorPermissionDenied,
                             NSLocalizedString(@"The password is wrong.", nil));
        }
        volume.locked = NO;
        volume.mounted = YES;
        return nil;
    case DUZFSActionLockVolume:
        if (volume.password == nil) {
            return MockError(DUErrorUnsupportedOperation,
                             NSLocalizedString(@"This volume is not encrypted.", nil));
        }
        volume.locked = YES;
        volume.mounted = NO;
        return nil;
    case DUZFSActionChangePassword:
        if (volume.password == nil || volume.locked) {
            return MockError(DUErrorUnsupportedOperation,
                             NSLocalizedString(@"Unlock the volume first.", nil));
        }
        volume.password = action.password;
        return nil;
    case DUZFSActionTakeSnapshot:
        for (DUZFSSnapshot *snapshot in volume.snapshots) {
            if ([snapshot.name isEqualToString:action.name]) {
                return [self duplicateName:action.name];
            }
        }
        [volume.snapshots addObject:[self snapshotNamed:action.name
                                               ofVolume:volume inPool:pool]];
        return nil;
    case DUZFSActionDeleteSnapshots:
        return [self deleteSnapshots:action.snapshots ofVolume:volume];
    case DUZFSActionRestoreSnapshot:
        return [self restoreVolume:volume toSnapshot:action.snapshots.firstObject];
    case DUZFSActionCopySnapshot:
        return [self copySnapshot:action.snapshots.firstObject ofVolume:volume
                           toName:action.name inPool:pool];
    default:
        return MockError(DUErrorUnsupportedOperation,
                         NSLocalizedString(@"This is not supported.", nil));
    }
}

- (DUZFSSnapshot *)snapshotOfVolume:(DUMockVolume *)volume
                          matching:(DUZFSSnapshot *)wanted
{
    for (DUZFSSnapshot *snapshot in volume.snapshots) {
        if ([snapshot.fullName isEqualToString:wanted.fullName]) {
            return snapshot;
        }
    }
    return nil;
}

- (NSError *)snapshotInUse:(DUZFSSnapshot *)snapshot
{
    if (snapshot.holdCount == 0 && snapshot.clones.count == 0) {
        return nil;
    }
    return MockError(DUErrorDeviceBusy,
        [NSString stringWithFormat:NSLocalizedString(
            @"The snapshot \"%@\" is in use.", nil), snapshot.name]);
}

- (NSError *)deleteSnapshots:(NSArray<DUZFSSnapshot *> *)wanted
                    ofVolume:(DUMockVolume *)volume
{
    NSMutableArray<DUZFSSnapshot *> *doomed = [NSMutableArray array];
    for (DUZFSSnapshot *candidate in wanted) {
        DUZFSSnapshot *snapshot = [self snapshotOfVolume:volume matching:candidate];
        if (snapshot == nil) {
            return [self noSuchItem];
        }
        NSError *busy = [self snapshotInUse:snapshot];
        if (busy != nil) {
            return busy;
        }
        [doomed addObject:snapshot];
    }
    [volume.snapshots removeObjectsInArray:doomed];
    return nil;
}

- (NSError *)restoreVolume:(DUMockVolume *)volume toSnapshot:(DUZFSSnapshot *)wanted
{
    DUZFSSnapshot *snapshot = [self snapshotOfVolume:volume matching:wanted];
    if (snapshot == nil) {
        return [self noSuchItem];
    }
    NSUInteger index = [volume.snapshots indexOfObjectIdenticalTo:snapshot];
    NSArray<DUZFSSnapshot *> *newer = [volume.snapshots subarrayWithRange:
        NSMakeRange(index + 1, volume.snapshots.count - index - 1)];
    for (DUZFSSnapshot *later in newer) {
        NSError *busy = [self snapshotInUse:later];
        if (busy != nil) {
            return busy;
        }
    }
    [volume.snapshots removeObjectsInArray:newer];
    volume.ownBytes = snapshot.referencedBytes;
    return nil;
}

- (NSError *)copySnapshot:(DUZFSSnapshot *)wanted
                 ofVolume:(DUMockVolume *)volume
                   toName:(NSString *)name
                   inPool:(DUMockPool *)pool
{
    DUZFSSnapshot *snapshot = [self snapshotOfVolume:volume matching:wanted];
    if (snapshot == nil) {
        return [self noSuchItem];
    }
    NSString *problem = [DUZFSAction problemWithName:name forPool:NO];
    if (problem != nil) {
        return MockError(DUErrorInvalidArgument, problem);
    }
    for (DUMockVolume *other in pool.volumes) {
        if ([other.path isEqualToString:name]) {
            return [self duplicateName:name];
        }
    }
    DUMockVolume *copy = [self addMockVolume:name toPool:pool own:0];
    copy.origin = snapshot.fullName;
    snapshot.clones = [snapshot.clones arrayByAddingObject:
        [pool.name stringByAppendingPathComponent:name]];
    return nil;
}

- (NSArray<DUMockVolume *> *)subtreeOf:(DUMockVolume *)volume inPool:(DUMockPool *)pool
{
    NSString *prefix = [volume.path stringByAppendingString:@"/"];
    NSMutableArray<DUMockVolume *> *subtree = [NSMutableArray array];
    for (DUMockVolume *other in pool.volumes) {
        if (other == volume || [other.path hasPrefix:prefix]) {
            [subtree addObject:other];
        }
    }
    return subtree;
}

- (NSError *)deleteVolume:(DUMockVolume *)volume fromPool:(DUMockPool *)pool
{
    NSArray<DUMockVolume *> *doomed = [self subtreeOf:volume inPool:pool];
    for (DUMockVolume *item in doomed) {
        for (DUZFSSnapshot *snapshot in item.snapshots) {
            NSError *busy = [self snapshotInUse:snapshot];
            if (busy != nil) {
                return busy;
            }
        }
    }
    [pool.volumes removeObjectsInArray:doomed];
    return nil;
}

- (NSError *)changeVolume:(DUMockVolume *)volume
                   inPool:(DUMockPool *)pool
                   action:(DUZFSAction *)action
{
    NSString *problem = [DUZFSAction problemWithName:action.name forPool:NO];
    if (problem != nil) {
        return MockError(DUErrorInvalidArgument, problem);
    }
    NSString *parent = volume.path.stringByDeletingLastPathComponent;
    NSString *path = parent.length > 0
        ? [parent stringByAppendingPathComponent:action.name] : action.name;
    if (![path isEqualToString:volume.path]) {
        for (DUMockVolume *other in pool.volumes) {
            if ([other.path isEqualToString:path]) {
                return [self duplicateName:action.name];
            }
        }
    }
    unsigned long long room = [self availableBytesOfPool:pool] +
        volume.reserveBytes;
    if (action.reserveBytes > room ||
        (action.quotaBytes > 0 && action.reserveBytes > action.quotaBytes)) {
        return [self noRoom];
    }
    NSString *oldPath = [volume.path copy];
    for (DUMockVolume *item in [self subtreeOf:volume inPool:pool]) {
        item.path = [path stringByAppendingString:
            [item.path substringFromIndex:oldPath.length]];
    }
    volume.quotaBytes = action.quotaBytes;
    volume.reserveBytes = action.reserveBytes;
    volume.compressed = action.compressed;
    return nil;
}

- (NSError *)addSpace:(DUZFSAction *)action toPool:(DUMockPool *)pool
{
    NSError *unusable = [self usabilityOfDevices:action.devices];
    if (unusable != nil) {
        return unusable;
    }
    DUZFSDisk *first = nil;
    for (DUZFSDisk *top in pool.disks) {
        if ([self isDataSet:top]) {
            first = top;
            break;
        }
    }
    NSMutableArray<DUZFSDisk *> *leaves = [NSMutableArray array];
    for (DUStorageObject *device in action.devices) {
        [leaves addObject:MockLeaf([self devicePathOfObject:device], DUZFSHealthOnline)];
        [self removeAllChildrenOf:device];
    }
    if (![first isGroup]) {
        [pool.disks addObjectsFromArray:leaves];
        return nil;
    }
    if (leaves.count != first.children.count) {
        return MockError(DUErrorInvalidArgument,
            [NSString stringWithFormat:NSLocalizedString(
                @"This pool grows by %lu disks at a time.", nil),
                (unsigned long)first.children.count]);
    }
    NSString *token = [NSString stringWithFormat:@"%@-%lu", first.kind,
                                (unsigned long)pool.disks.count];
    [pool.disks addObject:MockGroup(first.kind, token, leaves)];
    return nil;
}

- (NSError *)addSpare:(DUZFSAction *)action toPool:(DUMockPool *)pool
{
    NSError *unusable = [self usabilityOfDevices:action.devices];
    if (unusable != nil) {
        return unusable;
    }
    DUStorageObject *device = action.devices.firstObject;
    DUZFSDisk *leaf = MockLeaf([self devicePathOfObject:device], DUZFSHealthOnline);
    leaf.stateWord = @"AVAIL";
    [self removeAllChildrenOf:device];
    DUZFSDisk *spares = [self mockDiskWithToken:@"spares" in:pool.disks];
    if (spares == nil) {
        spares = MockGroup(@"spares", @"spares", @[ leaf ]);
        [pool.disks addObject:spares];
    } else {
        spares.children = [spares.children arrayByAddingObject:leaf];
        leaf.parent = spares;
    }
    return nil;
}

// Disks of the group that still hold all the data besides `disk`.
- (BOOL)disk:(DUZFSDisk *)disk canGoAwayFromPool:(DUMockPool *)pool
{
    DUZFSDisk *group = disk.parent;
    if (group == nil) {
        return NO;
    }
    NSUInteger others = 0;
    for (DUZFSDisk *sibling in group.children) {
        if (sibling != disk && sibling.health == DUZFSHealthOnline) {
            others++;
        }
    }
    if ([group.kind isEqualToString:kDUZFSLayoutMirror]) {
        return others > 0;
    }
    NSInteger parity = [group.kind hasPrefix:@"raidz"]
        ? [group.kind substringFromIndex:5].integerValue : 0;
    NSInteger down = (NSInteger)group.children.count - (NSInteger)others - 1;
    return down < parity;
}

- (NSError *)changeDisk:(DUZFSAction *)action inPool:(DUMockPool *)pool
{
    DUZFSDisk *disk = [self mockDiskWithToken:action.disk.token in:pool.disks];
    if (disk == nil || [disk isGroup]) {
        return [self noSuchItem];
    }
    BOOL spare = [disk.parent.kind isEqualToString:@"spares"];
    switch (action.kind) {
    case DUZFSActionTurnDiskOff:
        if (spare || ![self disk:disk canGoAwayFromPool:pool]) {
            return MockError(DUErrorDeviceBusy, NSLocalizedString(
                @"The data would be lost without this disk.", nil));
        }
        disk.health = DUZFSHealthOffline;
        disk.stateWord = @"OFFLINE";
        return nil;
    case DUZFSActionTurnDiskOn:
        disk.health = DUZFSHealthOnline;
        disk.stateWord = @"ONLINE";
        return nil;
    case DUZFSActionRemoveDisk:
        return [self removeDisk:disk fromPool:pool];
    default:
        break;
    }
    NSError *unusable = [self usabilityOfDevices:action.devices];
    if (unusable != nil) {
        return unusable;
    }
    DUStorageObject *device = action.devices.firstObject;
    DUZFSDisk *fresh = MockLeaf([self devicePathOfObject:device], DUZFSHealthOnline);
    [self removeAllChildrenOf:device];
    if (action.kind == DUZFSActionReplaceDisk) {
        disk.token = fresh.token;
        disk.devicePath = fresh.devicePath;
        disk.health = DUZFSHealthOnline;
        disk.stateWord = @"ONLINE";
        disk.note = nil;
        disk.checksumErrors = 0;
        return nil;
    }
    DUZFSDisk *group = disk.parent;
    if ([group.kind isEqualToString:kDUZFSLayoutMirror]) {
        group.children = [group.children arrayByAddingObject:fresh];
        fresh.parent = group;
        return nil;
    }
    if (group != nil) {
        return MockError(DUErrorUnsupportedOperation, NSLocalizedString(
            @"Only single and mirrored disks can have a second copy.", nil));
    }
    NSUInteger index = [pool.disks indexOfObjectIdenticalTo:disk];
    NSString *token = [NSString stringWithFormat:@"mirror-%lu", (unsigned long)index];
    pool.disks[index] = MockGroup(kDUZFSLayoutMirror, token, @[ disk, fresh ]);
    return nil;
}

- (NSError *)removeDisk:(DUZFSDisk *)disk fromPool:(DUMockPool *)pool
{
    DUZFSDisk *group = disk.parent;
    if ([group.kind isEqualToString:@"spares"]) {
        NSMutableArray *rest = [group.children mutableCopy];
        [rest removeObject:disk];
        group.children = rest;
        if (rest.count == 0) {
            [pool.disks removeObject:group];
        }
        return nil;
    }
    if ([group.kind isEqualToString:kDUZFSLayoutMirror]) {
        NSMutableArray<DUZFSDisk *> *rest = [group.children mutableCopy];
        [rest removeObject:disk];
        group.children = rest;
        if (rest.count == 1) {
            rest[0].parent = nil;
            pool.disks[[pool.disks indexOfObjectIdenticalTo:group]] = rest[0];
        }
        return nil;
    }
    NSUInteger sets = 0;
    for (DUZFSDisk *top in pool.disks) {
        sets += [self isDataSet:top] ? 1 : 0;
    }
    if (group == nil && sets > 1) {
        [pool.disks removeObject:disk];
        return nil;
    }
    return MockError(DUErrorUnsupportedOperation, NSLocalizedString(
        @"This disk cannot be removed without losing data.", nil));
}

#pragma mark - Pools as storage objects

- (BOOL)isPoolObject:(DUStorageObject *)object
{
    return [object isKindOfClass:[DUZFSPool class]] ||
        [object isKindOfClass:[DUZFSVolume class]];
}

- (void)checkPool:(DUStorageObject *)object
          repair:(BOOL)repair
        progress:(void (^)(double, NSString *))progress
      completion:(void (^)(NSError *))completion
{
    BOOL (^cancelCheck)(void) = self.verifyCancelCheck;
    [self spawnWork:^{
        for (NSUInteger i = 1; i <= kMockCheckSteps; i++) {
            if (cancelCheck != nil && cancelCheck()) {
                completion(MockError(DUErrorCancelled,
                                     NSLocalizedString(@"Cancelled.", nil)));
                return;
            }
            [NSThread sleepForTimeInterval:kMockCheckStepDelay];
            if (progress != NULL) {
                progress((double)i / (double)kMockCheckSteps,
                         repair ? NSLocalizedString(@"Repairing the disks...", nil)
                                : NSLocalizedString(@"Checking the data...", nil));
            }
        }
        [self.lock lock];
        DUMockPool *pool = [self mockPoolOf:object];
        pool.checkedDate = [NSDate date];
        if (repair) {
            NSMutableArray<DUZFSDisk *> *work = [pool.disks mutableCopy];
            while (work.count > 0) {
                DUZFSDisk *disk = work.lastObject;
                [work removeLastObject];
                [work addObjectsFromArray:disk.children];
                disk.checksumErrors = 0;
            }
        }
        [self.lock unlock];
        completion(nil);
    }];
}

// Mount, unmount and eject of pools and their volumes.
- (NSError *)setMounted:(BOOL)mounted poolObject:(DUStorageObject *)object
{
    DUMockPool *pool = [self mockPoolOf:object];
    if (pool == nil) {
        return [self noSuchItem];
    }
    if ([object isKindOfClass:[DUZFSPool class]]) {
        pool.imported = mounted;
        return nil;
    }
    DUMockVolume *volume = [self mockVolumeOf:object inPool:pool];
    if (volume == nil || volume.virtualDisk || volume.locked) {
        return MockError(DUErrorUnsupportedOperation,
                         NSLocalizedString(@"This volume cannot be mounted.", nil));
    }
    volume.mounted = mounted;
    return nil;
}

@end
