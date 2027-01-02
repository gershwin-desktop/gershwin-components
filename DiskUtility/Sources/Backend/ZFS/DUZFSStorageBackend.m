/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUZFSStorageBackendPrivate.h"

#import <stdlib.h>
#import <unistd.h>

#import "DUAuthorizationManager.h"
#import "DUParsing.h"
#import "DUStorageCapabilities.h"

NSString *const kDUZFSMediaDirectory = @"/media";

static const NSTimeInterval kReadTimeout = 10.0;
static const NSTimeInterval kChangeTimeout = 600.0;
// Below this zpool refuses a disk.
static const unsigned long long kMinimumDiskBytes = 64ULL * 1024 * 1024;

NSError *DUZFSCancelledError(void)
{
    return DUErrorMake(DUErrorCancelled,
                       NSLocalizedString(@"Cancelled.", nil));
}

BOOL DUZFSIsCancelled(DUZFSCancel cancel)
{
    return cancel != nil && cancel();
}

DUZFSProgress DUZFSSubProgress(DUZFSProgress progress, double from, double span)
{
    return ^(double fraction, NSString *message) {
        if (progress != nil) {
            progress(from + span * fraction, message);
        }
    };
}

BOOL DUZFSIsZFSPartition(DUStorageObject *object)
{
    if (![object isKindOfClass:[DUPartition class]]) {
        return NO;
    }
    DUPartition *partition = (DUPartition *)object;
    return [partition.filesystemType hasPrefix:@"zfs"] ||
        [partition.volume.filesystemType hasPrefix:@"zfs"] ||
        [partition.partitionType.lowercaseString
            containsString:@"freebsd-zfs"];
}

NSString *DUZFSCanonicalPath(NSString *path)
{
    char *resolved = realpath(path.fileSystemRepresentation, NULL);
    if (resolved == NULL) {
        return path;
    }
    NSString *result = [NSString stringWithUTF8String:resolved];
    free(resolved);
    return result;
}

@implementation DUZFSStorageBackend

- (instancetype)initWithBackend:(id<DUStorageBackend>)backend
{
    NSParameterAssert(backend != nil);
    if ((self = [super init]) != nil) {
        _wrappedBackend = backend;
        _usedIdentifiers = [NSSet set];
        _ejectedPoolNames = @[];
    }
    return self;
}

- (instancetype)init
{
    // Refused by the assertion there.
    id<DUStorageBackend> none = nil;
    return [self initWithBackend:none];
}

#pragma mark - Requests, carried out in the category files

- (void)verifyObject:(DUStorageObject *)object
            progress:(DUZFSProgress)progress
          completion:(void (^)(NSError *error))completion
{
    [self checkObject:object repair:NO progress:progress completion:completion];
}

- (void)repairObject:(DUStorageObject *)object
            progress:(DUZFSProgress)progress
          completion:(void (^)(NSError *error))completion
{
    [self checkObject:object repair:YES progress:progress
           completion:completion];
}

- (void)eraseObject:(DUStorageObject *)object options:(NSDictionary *)options
           progress:(DUZFSProgress)progress
         completion:(void (^)(NSError *error))completion
{
    [self eraseAsked:object options:options progress:progress
          completion:completion];
}

- (void)partitionDevice:(DUStorageObject *)device
               withPlan:(DUPartitionPlan *)plan
               progress:(DUZFSProgress)progress
             completion:(void (^)(NSError *error))completion
{
    [self partitionAsked:device withPlan:plan progress:progress
              completion:completion];
}

- (void)mountObject:(DUStorageObject *)object
         completion:(void (^)(NSError *error, NSString *mountPoint))completion
{
    [self mountAsked:object completion:completion];
}

- (void)unmountObject:(DUStorageObject *)object
           completion:(void (^)(NSError *error))completion
{
    [self unmountAsked:object completion:completion];
}

- (void)ejectObject:(DUStorageObject *)object
         completion:(void (^)(NSError *error))completion
{
    [self ejectAsked:object completion:completion];
}

- (void)restoreFromSource:(DUStorageObject *)source
              destination:(DUStorageObject *)destination
                  options:(NSDictionary *)options
                 progress:(DUZFSProgress)progress
               completion:(void (^)(NSError *error))completion
{
    [self restoreAsked:source destination:destination options:options
              progress:progress completion:completion];
}

- (void)performAction:(DUZFSAction *)action
             progress:(DUZFSProgress)progress
           completion:(void (^)(NSError *error))completion
{
    [self performAsked:action progress:progress completion:completion];
}

#pragma mark - Forwarding

// Methods defined here only to guard the wrapped ones; they exist only when
// the wrapped backend has them.
+ (BOOL)isGuardOfWrappedSelector:(SEL)selector
{
    NSString *name = NSStringFromSelector(selector);
    return [name isEqualToString:@"createRAIDSetNamed:level:members:"] ||
        [name isEqualToString:@"createRAIDWithName:level:members:"];
}

- (BOOL)respondsToSelector:(SEL)selector
{
    if ([[self class] isGuardOfWrappedSelector:selector]) {
        return [(id)_wrappedBackend respondsToSelector:selector];
    }
    return [super respondsToSelector:selector] ||
        [(id)_wrappedBackend respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector
{
    return [(id)_wrappedBackend respondsToSelector:selector]
        ? _wrappedBackend : [super forwardingTargetForSelector:selector];
}

- (NSError *)refusalForMemberPaths:(NSArray<NSString *> *)paths
{
    for (NSString *path in paths) {
        DUPartition *member = [[DUPartition alloc] initWithIdentifier:path];
        member.backendPath = path;
        NSError *refusal = [self refusalForObject:member];
        if (refusal != nil) {
            return refusal;
        }
    }
    return nil;
}

- (NSError *)createRAIDSetNamed:(NSString *)name level:(NSString *)level
                        members:(NSArray<NSString *> *)members
{
    return [self refusalForMemberPaths:members]
        ?: [(id)_wrappedBackend createRAIDSetNamed:name level:level
                                           members:members];
}

- (NSError *)createRAIDWithName:(NSString *)name level:(NSString *)level
                        members:(NSArray<NSString *> *)members
{
    return [self refusalForMemberPaths:members]
        ?: [(id)_wrappedBackend createRAIDWithName:name level:level
                                           members:members];
}

- (void)setVerifyCancelCheck:(BOOL (^)(void))check
{
    self.checkCancel = check;
    if ([_wrappedBackend respondsToSelector:
            @selector(setVerifyCancelCheck:)]) {
        [_wrappedBackend setVerifyCancelCheck:check];
    }
}

- (NSArray<NSString *> *)expectedToolNames
{
    NSArray<NSString *> *names =
        [_wrappedBackend respondsToSelector:@selector(expectedToolNames)]
            ? [_wrappedBackend expectedToolNames] : @[];
    return [names arrayByAddingObjectsFromArray:@[ @"zpool", @"zfs" ]];
}

// Without ZFS the program still does its job.
- (NSArray<NSString *> *)requiredToolNames
{
    return [_wrappedBackend respondsToSelector:@selector(requiredToolNames)]
        ? [_wrappedBackend requiredToolNames]
        : ([_wrappedBackend respondsToSelector:@selector(expectedToolNames)]
               ? [_wrappedBackend expectedToolNames] : @[]);
}

- (NSDictionary *)capabilitiesReport
{
    NSMutableDictionary *report =
        [[_wrappedBackend capabilitiesReport] mutableCopy];
    report[@"ZFS pools"] = [self zfsAvailable] ? @"yes" : @"no";
    return report;
}

#pragma mark - Tools

- (BOOL)zfsAvailable
{
    return [DUProcessRunner executablePathForName:@"zpool"] != nil &&
        [DUProcessRunner executablePathForName:@"zfs"] != nil;
}

- (NSError *)missingToolsError
{
    return [self zfsAvailable] ? nil : DUErrorMake(
        DUErrorBackendUnavailable,
        NSLocalizedString(@"The ZFS tools are not installed.", nil));
}

- (void)spawn:(void (^)(void))work
{
    NSThread *thread = [[NSThread alloc] initWithBlock:^{
        @autoreleasepool {
            work();
        }
    }];
    [thread start];
}

- (DUProcessResult *)read:(NSString *)tool
                arguments:(NSArray<NSString *> *)arguments
                    error:(NSError **)error
{
    NSString *path = [DUProcessRunner executablePathForName:tool];
    if (path == nil) {
        if (error != NULL) {
            *error = [self missingToolsError] ?: DUErrorMake(
                DUErrorBackendUnavailable,
                [NSString stringWithFormat:
                    NSLocalizedString(@"The %@ tool is not installed.", nil),
                    tool]);
        }
        return nil;
    }
    return [DUProcessRunner runExecutable:path
                                arguments:arguments
                              environment:@{ @"LC_ALL" : @"C" }
                                  timeout:kReadTimeout
                                    error:error];
}

- (DUProcessResult *)privileged:(NSString *)tool
                      arguments:(NSArray<NSString *> *)arguments
                          input:(NSString *)input
                          error:(NSError **)error
{
    NSString *path = [DUProcessRunner executablePathForName:tool];
    if (path == nil) {
        if (error != NULL) {
            *error = DUErrorMake(DUErrorBackendUnavailable,
                [NSString stringWithFormat:
                    NSLocalizedString(@"The %@ tool is not installed.", nil),
                    tool]);
        }
        return nil;
    }
    NSError *runError = nil;
    DUProcessResult *result =
        [[DUAuthorizationManager sharedManager] runPrivileged:path
                                                         args:arguments
                                                standardInput:input
                                                      timeout:kChangeTimeout
                                                        error:&runError];
    if (runError != nil) {
        if (error != NULL) {
            *error = runError;
        }
        return nil;
    }
    return result;
}

- (NSError *)errorFromResult:(DUProcessResult *)result
                     failure:(NSString *)failure
{
    if (result != nil && [result exitedWithStatus:0]) {
        return nil;
    }
    NSString *detail = [DUParsing trimmedString:result.standardError] ?: @"";
    BOOL busy = [detail rangeOfString:@"busy"].location != NSNotFound ||
        [detail rangeOfString:@"in use"].location != NSNotFound;
    NSString *text = busy
        ? NSLocalizedString(@"It is in use. Close the programs and windows "
                            @"that use it, then try again.", nil)
        : failure;
    return [NSError errorWithDomain:DUStorageErrorDomain
                               code:busy ? DUErrorDeviceBusy
                                         : DUErrorFilesystemError
                           userInfo:@{ NSLocalizedDescriptionKey : text,
                                       kDUBackendDetailKey : detail }];
}

- (NSError *)run:(NSString *)tool arguments:(NSArray<NSString *> *)arguments
         failure:(NSString *)failure
{
    return [self run:tool arguments:arguments input:nil failure:failure];
}

- (NSError *)run:(NSString *)tool arguments:(NSArray<NSString *> *)arguments
           input:(NSString *)input failure:(NSString *)failure
{
    NSError *error = nil;
    DUProcessResult *result = [self privileged:tool arguments:arguments
                                         input:input error:&error];
    return result == nil ? error
                         : [self errorFromResult:result failure:failure];
}

#pragma mark - Reading pools

- (NSString *)controlDevicePath
{
    return @"/dev/zfs";
}

// Only without the kernel module can there be no pool in use. Any other
// failure, such as a device that may not be opened, says nothing about that.
- (BOOL)moduleMissing:(DUProcessResult *)result
{
    if ([result exitedWithStatus:0]) {
        return NO;
    }
    NSString *text = [NSString stringWithFormat:@"%@%@",
                      result.standardError, result.standardOutput];
    return ![[NSFileManager defaultManager]
               fileExistsAtPath:[self controlDevicePath]] ||
        [text containsString:@"modules are not loaded"] ||
        [text containsString:@"cannot be auto-loaded"];
}

// zpool list and status; no datasets.
- (NSArray<DUZFSPool *> *)poolsWithDisks:(NSError **)error
{
    if (![self zfsAvailable]) {
        return @[];
    }
    NSString *const columns = [DUZFSParser poolListColumns];
    NSError *runError = nil;
    DUProcessResult *list =
        [self read:@"zpool" arguments:@[ @"list", @"-H", @"-p", @"-o", columns ]
             error:&runError];
    DUProcessResult *status = nil;
    if (list != nil && [list exitedWithStatus:0]) {
        status = [self read:@"zpool"
                  arguments:@[ @"status", @"-P", @"-L", @"-p", @"-v" ]
                      error:&runError];
    }
    if (list != nil && [self moduleMissing:list]) {
        return @[];
    }
    if (status == nil || ![status exitedWithStatus:0]) {
        if (error != NULL) {
            *error = DUErrorMake(DUErrorDiscoveryFailed,
                NSLocalizedString(@"The state of the ZFS pools could not be "
                                  @"read.", nil));
        }
        return nil;
    }
    NSArray<DUZFSPool *> *pools =
        [DUZFSParser poolsFromList:list.standardOutput];
    [DUZFSParser applyStatus:status.standardOutput toPools:pools];
    return pools;
}

- (NSArray<DUZFSPool *> *)importedPools:(NSError **)error
{
    NSArray<DUZFSPool *> *pools = [self poolsWithDisks:error];
    if (pools.count == 0) {
        return pools;
    }
    NSError *runError = nil;
    DUProcessResult *datasets =
        [self read:@"zfs"
         arguments:@[ @"list", @"-H", @"-p", @"-t", @"filesystem,volume",
                      @"-o", [DUZFSParser datasetListColumns] ]
             error:&runError];
    if (datasets == nil) {
        if (error != NULL) {
            *error = runError;
        }
        return nil;
    }
    // A pool that disappeared since the list makes zfs fail; the rest it
    // still lists counts, but nothing at all is no answer.
    NSArray<DUZFSVolume *> *volumes =
        [DUZFSParser volumesFromList:datasets.standardOutput];
    if (volumes.count == 0 && ![datasets exitedWithStatus:0]) {
        if (error != NULL) {
            *error = DUErrorMake(DUErrorDiscoveryFailed,
                NSLocalizedString(@"The volumes of the ZFS pools could not be "
                                  @"read.", nil));
        }
        return nil;
    }
    NSMutableSet<NSString *> *listed = [NSMutableSet set];
    for (DUZFSVolume *volume in volumes) {
        [listed addObject:volume.poolName];
    }
    [DUZFSParser attachVolumes:volumes toPools:pools];
    for (DUZFSPool *pool in pools) {
        // Every pool has at least its root; without it, nothing is known
        // about what lives there.
        pool.unreadable = ![listed containsObject:pool.poolName];
        [self applyCapabilitiesToPool:pool];
    }
    return pools;
}

- (DUZFSPool *)freshPoolNamed:(NSString *)name error:(NSError **)error
{
    NSArray<DUZFSPool *> *pools = [self importedPools:error];
    for (DUZFSPool *pool in pools) {
        if (![pool.poolName isEqualToString:name]) {
            continue;
        }
        if (!pool.unreadable) {
            return pool;
        }
        if (error != NULL) {
            *error = DUErrorMake(DUErrorDiscoveryFailed,
                [NSString stringWithFormat:NSLocalizedString(
                    @"The volumes of the pool \"%@\" could not be read.", nil),
                    name]);
        }
        return nil;
    }
    if (pools != nil && error != NULL) {
        *error = DUErrorMake(DUErrorDeviceNotFound,
            [NSString stringWithFormat:
                NSLocalizedString(@"The pool \"%@\" is no longer there.", nil),
                name]);
    }
    return nil;
}

#pragma mark - Matching disks

// Names the kernel gives in place of the node, where they are not links.
- (NSString *)providerOfLabel:(NSString *)path
{
    NSString *glabel = [DUProcessRunner executablePathForName:@"glabel"];
    if (glabel == nil || ![path hasPrefix:@"/dev/"]) {
        return path;
    }
    DUProcessResult *result =
        [DUProcessRunner runExecutable:glabel arguments:@[ @"status", @"-s" ]
                           environment:nil timeout:kReadTimeout error:NULL];
    NSString *label = [path substringFromIndex:5];
    NSString *partition = @"";
    // The partitions of a disk known by identifier are not listed themselves.
    NSRange p = [label rangeOfString:@"p" options:NSBackwardsSearch];
    if ([label hasPrefix:@"diskid/"] && p.location != NSNotFound &&
        p.location + 1 < label.length &&
        [[label substringFromIndex:p.location + 1]
            rangeOfCharacterFromSet:[[NSCharacterSet
                decimalDigitCharacterSet] invertedSet]].location
            == NSNotFound) {
        partition = [label substringFromIndex:p.location];
        label = [label substringToIndex:p.location];
    }
    for (NSString *line in
             [result.standardOutput componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *words = [[line
            stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]]
            componentsSeparatedByString:@" "];
        if ([words.firstObject isEqualToString:label] && words.count > 1) {
            return [NSString stringWithFormat:@"/dev/%@%@",
                    words.lastObject, partition];
        }
    }
    return path;
}

// Whether the disk zpool names leaf is the disk or partition object.
- (BOOL)leaf:(NSString *)leaf isObject:(DUStorageObject *)object
{
    NSString *node = object.backendPath;
    if (node.length == 0) {
        return NO;
    }
    NSString *resolved = DUZFSCanonicalPath(leaf);
    if ([resolved isEqualToString:DUZFSCanonicalPath(node)]) {
        return YES;
    }
    if ([[NSFileManager defaultManager] fileExistsAtPath:leaf]) {
        return NO;
    }
    if ([object isKindOfClass:[DUPartition class]]) {
        DUPartition *partition = (DUPartition *)object;
        NSString *last = leaf.lastPathComponent;
        if ([partition.name isEqualToString:last] ||
            (partition.partitionUUID.length > 0 &&
             [partition.partitionUUID caseInsensitiveCompare:last]
                 == NSOrderedSame)) {
            return YES;
        }
    }
    return [DUZFSCanonicalPath([self providerOfLabel:leaf])
        isEqualToString:DUZFSCanonicalPath(node)];
}

static BOOL DUZFSIsBlockRow(DUStorageObject *object)
{
    return [object isKindOfClass:[DUStorageDevice class]] ||
        [object isKindOfClass:[DUPartition class]];
}

// object, what is on it and what it is on.
static NSArray<DUStorageObject *> *DUZFSFamily(DUStorageObject *object)
{
    NSMutableArray<DUStorageObject *> *family =
        [NSMutableArray arrayWithArray:[object flattenObjects]];
    for (DUStorageObject *above = object.parent; above != nil;
         above = above.parent) {
        [family addObject:above];
    }
    return family;
}

// Whether node is a partition of the disk node disk.
static BOOL DUZFSIsPartitionNode(NSString *node, NSString *disk)
{
    if (![node hasPrefix:disk] || node.length <= disk.length) {
        return NO;
    }
    NSString *rest = [node substringFromIndex:disk.length];
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    // sda1, but nvme0n1p1 and da0p1 or ada0s1a.
    if ([digits characterIsMember:[disk characterAtIndex:disk.length - 1]]) {
        unichar first = [rest characterAtIndex:0];
        return (first == 'p' || first == 's') && rest.length > 1 &&
            [digits characterIsMember:[rest characterAtIndex:1]];
    }
    return [digits characterIsMember:[rest characterAtIndex:0]] ||
        ((([rest hasPrefix:@"p"] || [rest hasPrefix:@"s"]) &&
          rest.length > 1 &&
          [digits characterIsMember:[rest characterAtIndex:1]]));
}

- (NSArray<DUZFSPool *> *)poolsUsing:(DUStorageObject *)object
                             inPools:(NSArray<DUZFSPool *> *)pools
{
    NSMutableArray<DUZFSPool *> *using = [NSMutableArray array];
    NSArray<DUStorageObject *> *family = DUZFSFamily(object);
    for (DUZFSPool *pool in pools) {
        BOOL used = NO;
        for (NSString *leaf in pool.devicePaths) {
            for (DUStorageObject *member in family) {
                used = used ||
                    (DUZFSIsBlockRow(member) && [self leaf:leaf isObject:member]);
            }
            // A stale tree may lack partitions a whole disk has by now.
            if ([object isKindOfClass:[DUStorageDevice class]] &&
                object.backendPath.length > 0) {
                used = used || DUZFSIsPartitionNode(
                    DUZFSCanonicalPath(leaf),
                    DUZFSCanonicalPath(object.backendPath));
            }
        }
        if (used) {
            [using addObject:pool];
        }
    }
    return using;
}

- (NSArray<NSString *> *)swapNodes
{
    NSMutableArray<NSString *> *nodes = [NSMutableArray array];
    NSString *table = [NSString stringWithContentsOfFile:@"/proc/swaps"
                                                encoding:NSUTF8StringEncoding
                                                   error:NULL];
    NSString *swapctl = [DUProcessRunner executablePathForName:@"swapctl"];
    if (table == nil && swapctl != nil) {
        table = [DUProcessRunner runExecutable:swapctl arguments:@[ @"-l" ]
                                   environment:nil timeout:kReadTimeout
                                         error:NULL].standardOutput;
    }
    for (NSString *line in [table componentsSeparatedByString:@"\n"]) {
        NSString *first = [line componentsSeparatedByCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]].firstObject;
        if ([first hasPrefix:@"/dev/"]) {
            [nodes addObject:DUZFSCanonicalPath(first)];
        }
    }
    return nodes;
}

- (NSError *)refusalForObject:(DUStorageObject *)object
{
    NSError *error = nil;
    NSArray<DUZFSPool *> *pools = [self poolsWithDisks:&error];
    if (pools == nil) {
        return error;
    }
    DUZFSPool *pool = [self poolsUsing:object inPools:pools].firstObject;
    if (pool != nil) {
        return DUErrorMake(DUErrorDeviceBusy,
            [NSString stringWithFormat:
                NSLocalizedString(@"\"%@\" is part of the pool \"%@\". Eject "
                                  @"or delete the pool first.", nil),
                object.displayName ?: object.backendPath, pool.poolName]);
    }
    NSArray<NSString *> *swap = [self swapNodes];
    for (DUStorageObject *row in [object flattenObjects]) {
        if (row.backendPath.length > 0 &&
            [swap containsObject:DUZFSCanonicalPath(row.backendPath)]) {
            return DUErrorMake(DUErrorDeviceBusy,
                NSLocalizedString(@"This disk holds memory of the running "
                                  @"system and cannot be changed.", nil));
        }
    }
    return nil;
}

#pragma mark - Discovery

// The kernel's virtual disk nodes carry no name; the links of the tools do.
- (void)nameVirtualDisks:(NSArray<DUStorageObject *> *)roots
{
    NSString *links = @"/dev/zvol";
    NSMutableDictionary<NSString *, NSString *> *names =
        [NSMutableDictionary dictionary];
    for (NSString *relative in
             [[NSFileManager defaultManager] enumeratorAtPath:links]) {
        NSString *path = [links stringByAppendingPathComponent:relative];
        NSString *node = DUZFSCanonicalPath(path);
        if (![node isEqualToString:path]) {
            names[node] = relative.lastPathComponent;
        }
    }
    for (DUStorageObject *root in roots) {
        NSString *name = root.backendPath != nil
            ? names[DUZFSCanonicalPath(root.backendPath)] : nil;
        if (name != nil && [root isKindOfClass:[DUStorageDevice class]]) {
            root.displayName = [NSString stringWithFormat:
                NSLocalizedString(@"%@ Virtual Disk \"%@\"", @"size, name"),
                [DUParsing humanReadableSizeFromBytes:
                    ((DUStorageDevice *)root).capacityBytes], name];
        }
    }
}

// Name and guid of the pool on a disk or partition; empty when there is none,
// nil when it cannot be told without administrator rights.
- (NSDictionary<NSString *, NSString *> *)labelOfNode:(NSString *)node
{
    if ([DUProcessRunner executablePathForName:@"lsblk"] != nil) {
        // The udev database knows all three, and everybody may read it.
        DUProcessResult *result =
            [self read:@"lsblk"
             arguments:@[ @"-dnP", @"-o", @"FSTYPE,UUID,LABEL", node ]
                 error:NULL];
        NSArray<NSString *> *parts =
            [result.standardOutput componentsSeparatedByString:@"\""];
        if (parts.count >= 6) {
            if (![parts[1] isEqualToString:@"zfs_member"]) {
                return @{};
            }
            if (parts[3].length > 0 && parts[5].length > 0) {
                return @{ @"guid" : parts[3], @"name" : parts[5] };
            }
        }
    }
    if (access(node.fileSystemRepresentation, R_OK) != 0) {
        return nil;
    }
    DUProcessResult *zdb = [self read:@"zdb" arguments:@[ @"-l", node ]
                                error:NULL];
    return zdb != nil ? [DUZFSParser labelFromZdb:zdb.standardOutput] : nil;
}

// A pool may sit on a partition or on a whole disk without partition table.
static BOOL DUZFSMayHoldPool(DUStorageObject *object)
{
    if (DUZFSIsZFSPartition(object)) {
        return YES;
    }
    if (![object isKindOfClass:[DUStorageDevice class]]) {
        return NO;
    }
    DUStorageDevice *device = (DUStorageDevice *)object;
    return device.children.count == 0 && !device.optical &&
        !device.mediumEjected && device.capacityBytes > 0 &&
        device.backendPath.length > 0;
}

// Pools found on disks that no pool in use has, one per pool.
- (NSArray<DUZFSPool *> *)ejectedPoolsIn:(NSArray<DUStorageObject *> *)roots
                                imported:(NSArray<DUZFSPool *> *)imported
{
    NSMutableDictionary<NSString *, DUZFSPool *> *found =
        [NSMutableDictionary dictionary];
    NSMutableArray<DUZFSPool *> *pools = [NSMutableArray array];
    NSMutableSet<NSString *> *unidentified = [NSMutableSet set];
    if (![self zfsAvailable]) {
        self.unidentifiedIdentifiers = unidentified;
        return pools;
    }
    for (DUStorageObject *root in roots) {
        for (DUStorageObject *object in [root flattenObjects]) {
            if (!DUZFSMayHoldPool(object) ||
                [self poolsUsing:object inPools:imported].count > 0) {
                continue;
            }
            NSDictionary<NSString *, NSString *> *label =
                [self labelOfNode:object.backendPath];
            if (label == nil) {
                // Mounting finds out, with administrator rights.
                object.capabilities.canMount = YES;
                if (DUZFSIsZFSPartition(object)) {
                    object.capabilities.canVerify = YES;
                    object.capabilities.canRepair = YES;
                }
                [unidentified addObject:object.identifier];
                continue;
            }
            if (label[@"guid"] == nil || label[@"name"] == nil) {
                continue;
            }
            DUZFSPool *pool = found[label[@"guid"]];
            if (pool == nil) {
                pool = [[DUZFSPool alloc] initWithIdentifier:
                    [@"zfs-pool-" stringByAppendingString:label[@"guid"]]];
                pool.guid = label[@"guid"];
                pool.poolName = label[@"name"];
                pool.displayName = label[@"name"];
                pool.backendPath = label[@"name"];
                found[pool.guid] = pool;
                [pools addObject:pool];
            }
            DUZFSDisk *disk = [[DUZFSDisk alloc] init];
            disk.kind = @"disk";
            disk.token = object.backendPath;
            disk.devicePath = object.backendPath;
            pool.disks = [pool.disks arrayByAddingObject:disk];
        }
    }
    self.unidentifiedIdentifiers = unidentified;
    return pools;
}

// While it is not known which disks are in pools, none that could be is
// touched.
- (void)forbidZFSDisksIn:(NSArray<DUStorageObject *> *)roots
{
    NSMutableSet<NSString *> *used = [NSMutableSet set];
    for (DUStorageObject *root in roots) {
        for (DUStorageObject *object in [root flattenObjects]) {
            if (!DUZFSIsZFSPartition(object) &&
                !(DUZFSMayHoldPool(object) &&
                  [self labelOfNode:object.backendPath][@"guid"] != nil)) {
                continue;
            }
            for (DUStorageObject *above = object; above != nil;
                 above = above.parent) {
                [used addObject:above.identifier];
                DUZFSForbidChanges(above);
            }
        }
    }
    self.usedIdentifiers = used;
}

- (NSArray<DUStorageObject *> *)discoverStorageObjects:(NSError **)error
{
    NSArray<DUStorageObject *> *roots =
        [_wrappedBackend discoverStorageObjects:error];
    if (roots == nil) {
        return nil;
    }
    NSError *poolError = nil;
    NSArray<DUZFSPool *> *pools = [self importedPools:&poolError];
    if (pools == nil) {
        if (self.poolsWereRead) {
            // What was shown before is closer to the truth than disks whose
            // pools have vanished from the list.
            if (error != NULL) {
                *error = poolError;
            }
            return nil;
        }
        NSLog(@"Disk Utility: %@", poolError.localizedDescription);
        [self nameVirtualDisks:roots];
        [self forbidZFSDisksIn:roots];
        return roots;
    }
    self.poolsWereRead = YES;
    NSArray<DUZFSPool *> *ejected = [self ejectedPoolsIn:roots imported:pools];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (DUZFSPool *pool in ejected) {
        [names addObject:pool.poolName];
    }
    self.ejectedPoolNames = names;
    [self nameVirtualDisks:roots];
    return [self mergePools:[pools arrayByAddingObjectsFromArray:ejected]
                   intoTree:roots];
}

static void DUZFSForbidChanges(DUStorageObject *object)
{
    DUStorageCapabilities *capabilities = object.capabilities;
    capabilities.canErase = NO;
    capabilities.canPartition = NO;
    capabilities.canResize = NO;
    capabilities.canMount = NO;
    capabilities.canVerify = NO;
    capabilities.canRepair = NO;
    capabilities.canRestore = NO;
    capabilities.canCreateRAID = NO;
    capabilities.canBlankDisc = NO;
    capabilities.canToggleJournaling = NO;
}

static void DUZFSForbidEject(DUStorageObject *object)
{
    object.capabilities.canEject = NO;
    object.capabilities.canUnmount = NO;
}

static unsigned long long DUZFSSizeOf(DUStorageObject *object)
{
    if ([object isKindOfClass:[DUStorageDevice class]]) {
        return ((DUStorageDevice *)object).capacityBytes;
    }
    return ((DUPartition *)object).sizeBytes;
}

static BOOL DUZFSIsReadOnly(DUStorageObject *object)
{
    for (DUStorageObject *row = object; row != nil; row = row.parent) {
        if (([row isKindOfClass:[DUStorageDevice class]] &&
             ((DUStorageDevice *)row).readOnly) ||
            ([row isKindOfClass:[DUPartition class]] &&
             ((DUPartition *)row).readOnly)) {
            return YES;
        }
    }
    return NO;
}

static void DUZFSRemoveZFSVolume(DUPartition *partition)
{
    if ([partition.volume.filesystemType hasPrefix:@"zfs"]) {
        [partition removeChild:partition.volume];
        partition.volume = nil;
    }
}

// A node like "sdb1" means nothing to most people.
- (void)nameDisksOfPool:(DUZFSPool *)pool at:(NSString *)leaf
                   like:(DUStorageObject *)row
{
    DUStorageObject *whole = row;
    while (whole.parent != nil) {
        whole = whole.parent;
    }
    if (![whole isKindOfClass:[DUStorageDevice class]] ||
        whole.displayName.length == 0) {
        return;
    }
    for (DUZFSDisk *disk in [pool flattenedDisks]) {
        if (!disk.isGroup && [disk.devicePath isEqualToString:leaf]) {
            disk.diskName = [NSString stringWithFormat:@"%@ (%@)",
                whole.displayName, row.backendPath.lastPathComponent];
        }
    }
}

- (NSArray<DUStorageObject *> *)mergePools:(NSArray<DUZFSPool *> *)pools
                                  intoTree:(NSArray<DUStorageObject *> *)roots
{
    NSMutableArray<DUStorageObject *> *rows = [NSMutableArray array];
    for (DUStorageObject *root in roots) {
        [rows addObjectsFromArray:[root flattenObjects]];
    }
    NSMutableSet<NSString *> *used = [NSMutableSet set];
    for (DUZFSPool *pool in pools) {
        for (NSString *leaf in pool.devicePaths) {
            for (DUStorageObject *row in rows) {
                if (!DUZFSIsBlockRow(row) || ![self leaf:leaf isObject:row]) {
                    continue;
                }
                [self nameDisksOfPool:pool at:leaf like:row];
                row.pool = pool;
                if (!pool.imported) {
                    row.capabilities.canErase = !DUZFSIsReadOnly(row);
                } else {
                    for (DUStorageObject *above = row; above != nil;
                         above = above.parent) {
                        [used addObject:above.identifier];
                        DUZFSForbidChanges(above);
                        if (pool.holdsRunningSystem || pool.unreadable) {
                            DUZFSForbidEject(above);
                        }
                    }
                }
                if ([row isKindOfClass:[DUPartition class]]) {
                    DUPartition *partition = (DUPartition *)row;
                    partition.displayName = [NSString stringWithFormat:
                        NSLocalizedString(@"Pool \"%@\" (%@)", nil),
                        pool.poolName,
                        [DUParsing humanReadableSizeFromBytes:
                                       partition.sizeBytes]];
                    DUZFSRemoveZFSVolume(partition);
                }
            }
        }
    }
    self.usedIdentifiers = used;

    NSMutableArray<DUStorageObject *> *merged =
        [NSMutableArray arrayWithArray:roots];
    for (DUZFSPool *pool in pools) {
        [self applyCapabilitiesToPool:pool];
        [merged addObject:pool];
    }
    for (DUStorageObject *row in rows) {
        if (row.pool != nil) {
            DUStorageCapabilities *whole = row.pool.capabilities;
            row.capabilities.canMount = whole.canMount;
            row.capabilities.canUnmount = whole.canUnmount;
            row.capabilities.canVerify = whole.canVerify;
            row.capabilities.canRepair = whole.canRepair;
        }
    }
    for (DUStorageObject *root in roots) {
        [self applyPartsToDisk:root];
    }
    if ([self zfsAvailable]) {
        for (DUStorageObject *object in [self usableDevicesIn:roots]) {
            object.capabilities.canCreateRAID = YES;
        }
    }
    return merged;
}

#pragma mark - Capabilities

static BOOL DUZFSHoldsSystemVolume(DUStorageObject *object)
{
    for (DUStorageObject *row in [object flattenObjects]) {
        if ([row isKindOfClass:[DUZFSVolume class]] &&
            ((DUZFSVolume *)row).systemVolume) {
            return YES;
        }
    }
    return NO;
}

// A disk with a pool among its partitions does for each of them what fits it.
- (void)applyPartsToDisk:(DUStorageObject *)disk
{
    if (![disk isKindOfClass:[DUStorageDevice class]] ||
        ![self hasPoolPartition:disk]) {
        return;
    }
    BOOL external = !((DUStorageDevice *)disk).connectionIsInternal;
    for (DUStorageObject *part in disk.children) {
        if (part.capabilities.canMount) {
            disk.capabilities.canMount = YES;
        }
        if (part.capabilities.canVerify) {
            disk.capabilities.canVerify = YES;
        }
        if (part.capabilities.canRepair) {
            disk.capabilities.canRepair = YES;
        }
        // The other volumes of a built-in disk may be the running system.
        if (external && part.pool.capabilities.canUnmount) {
            disk.capabilities.canUnmount = YES;
        }
    }
}

- (BOOL)hasPoolPartition:(DUStorageObject *)disk
{
    for (DUStorageObject *part in disk.children) {
        if (part.pool != nil ||
            (DUZFSIsZFSPartition(part) &&
             [self.unidentifiedIdentifiers containsObject:part.identifier])) {
            return YES;
        }
    }
    return NO;
}

- (void)applyCapabilitiesToPool:(DUZFSPool *)pool
{
    DUStorageCapabilities *capabilities =
        [DUStorageCapabilities capabilitiesWithAll:NO];
    if (!pool.imported) {
        capabilities.canMount = YES;
        // The check opens the pool and ejects it again.
        capabilities.canVerify = YES;
        capabilities.canRepair = YES;
        pool.capabilities = capabilities;
        return;
    }
    capabilities.canVerify = YES;
    capabilities.canRepair = !pool.readOnly && !pool.unreadable;
    capabilities.canEject = !pool.holdsRunningSystem && !pool.unreadable;
    capabilities.canUnmount = capabilities.canEject;
    pool.capabilities = capabilities;

    for (DUStorageObject *row in [pool flattenObjects]) {
        if (![row isKindOfClass:[DUZFSVolume class]]) {
            continue;
        }
        DUZFSVolume *volume = (DUZFSVolume *)row;
        BOOL writable = !pool.readOnly;
        // The root dataset of a pool cannot be destroyed or renamed.
        BOOL ownVolume =
            [volume.datasetName rangeOfString:@"/"].location != NSNotFound;
        DUStorageCapabilities *own =
            [DUStorageCapabilities capabilitiesWithAll:NO];
        own.canMount = volume.capabilities.canMount && !volume.mounted;
        own.canUnmount = volume.mounted && !volume.systemVolume;
        own.canErase = writable && ownVolume && !volume.virtualDisk &&
            !DUZFSHoldsSystemVolume(volume);
        own.canVerify = YES;
        own.canRepair = writable;
        own.canRestore = !volume.virtualDisk;
        volume.capabilities = own;
    }
}

- (BOOL)supportsOperation:(NSString *)op forObject:(DUStorageObject *)object
{
    DUZFSPool *pool = [DUZFSPool poolOfObject:object];
    if (pool != nil) {
        [self applyCapabilitiesToPool:pool];
        DUStorageCapabilities *capabilities = object.capabilities;
        NSDictionary<NSString *, NSNumber *> *answers = @{
            kDUOperationVerify : @(capabilities.canVerify),
            kDUOperationRepair : @(capabilities.canRepair),
            kDUOperationErase : @(capabilities.canErase),
            kDUOperationMount : @(capabilities.canMount),
            kDUOperationUnmount : @(capabilities.canUnmount),
            kDUOperationEject : @(capabilities.canEject),
            kDUOperationRestore : @(capabilities.canRestore),
        };
        return answers[op].boolValue;
    }
    BOOL partWise = [@[ kDUOperationVerify, kDUOperationRepair,
        kDUOperationMount, kDUOperationUnmount ] containsObject:op];
    if (partWise && object.pool != nil) {
        return [self supportsOperation:op forObject:object.pool];
    }
    if (partWise && [self hasPoolPartition:object]) {
        for (DUStorageObject *part in object.children) {
            if ([self supportsOperation:op forObject:part]) {
                return YES;
            }
        }
        return NO;
    }
    if ([self.usedIdentifiers containsObject:object.identifier] &&
        [@[ kDUOperationVerify, kDUOperationRepair, kDUOperationErase,
            kDUOperationPartition, kDUOperationMount, kDUOperationRestore ]
            containsObject:op]) {
        return NO;
    }
    if (partWise && ![op isEqualToString:kDUOperationUnmount] &&
        [self.unidentifiedIdentifiers containsObject:object.identifier]) {
        return [op isEqualToString:kDUOperationMount] ||
            DUZFSIsZFSPartition(object);
    }
    return [_wrappedBackend supportsOperation:op forObject:object];
}

- (NSArray<NSDictionary *> *)supportedFormatsForObject:(DUStorageObject *)object
{
    BOOL volume = [object isKindOfClass:[DUZFSVolume class]];
    if ([object isKindOfClass:[DUZFSPool class]] ||
        (volume && ((DUZFSVolume *)object).virtualDisk)) {
        return @[];
    }
    NSArray<NSDictionary *> *formats = @[];
    if (!volume &&
        [_wrappedBackend respondsToSelector:
            @selector(supportedFormatsForObject:)]) {
        formats = [_wrappedBackend supportedFormatsForObject:object];
    }
    // A virtual disk would hold a pool inside the pool that holds it.
    if (!volume && ([object.backendPath hasPrefix:@"/dev/zd"] ||
                    [object.backendPath hasPrefix:@"/dev/zvol"] ||
                    !object.capabilities.canErase)) {
        return formats;
    }
    BOOL available = [self zfsAvailable];
    if (!available) {
        BOOL listsMissing = NO;
        for (NSDictionary *format in formats) {
            listsMissing = listsMissing ||
                ![format[kDUFormatCanFormatKey] boolValue];
        }
        if (!listsMissing) {
            return formats;
        }
    }
    NSMutableArray<NSDictionary *> *all = [formats mutableCopy];
    for (NSArray<NSString *> *entry in @[
             @[ kDUZFSFormat, NSLocalizedString(@"ZFS", nil) ],
             @[ kDUZFSEncryptedFormat,
                NSLocalizedString(@"ZFS (Encrypted)", nil) ] ]) {
        [all addObject:@{
            kDUFormatIdentifierKey : entry[0],
            kDUFormatDisplayNameKey : entry[1],
            kDUFormatCanFormatKey : @(available),
            kDUFormatMinBytesKey : @(kMinimumDiskBytes),
        }];
    }
    return all;
}

#pragma mark - Devices for pools

- (NSArray<DUStorageObject *> *)usableDevicesIn:
    (NSArray<DUStorageObject *> *)roots
{
    NSMutableArray<DUStorageObject *> *usable = [NSMutableArray array];
    NSArray<NSString *> *swap = [self swapNodes];
    NSSet<NSString *> *used = self.usedIdentifiers;
    for (DUStorageObject *root in roots) {
        if (![root isKindOfClass:[DUStorageDevice class]] ||
            ((DUStorageDevice *)root).readOnly ||
            ((DUStorageDevice *)root).mediumEjected ||
            ((DUStorageDevice *)root).mediumUnchecked ||
            ((DUStorageDevice *)root).optical ||
            [root.backendPath hasPrefix:@"/dev/zd"] ||
            [root.backendPath hasPrefix:@"/dev/zvol"]) {
            continue;
        }
        for (DUStorageObject *object in [root flattenObjects]) {
            if (!DUZFSIsBlockRow(object) || DUZFSSizeOf(object)
                    < kMinimumDiskBytes) {
                continue;
            }
            BOOL free = [object isKindOfClass:[DUStorageDevice class]]
                ? object.capabilities.canPartition
                : object.capabilities.canErase;
            for (DUStorageObject *row in [object flattenObjects]) {
                if ([used containsObject:row.identifier] ||
                    ([row isKindOfClass:[DUStorageVolume class]] &&
                     ((DUStorageVolume *)row).mounted) ||
                    (row.backendPath.length > 0 &&
                     [swap containsObject:
                               DUZFSCanonicalPath(row.backendPath)])) {
                    free = NO;
                }
            }
            if ([object isKindOfClass:[DUPartition class]] &&
                ((DUPartition *)object).readOnly) {
                free = NO;
            }
            if (free) {
                [usable addObject:object];
            }
        }
    }
    return usable;
}

- (DUStorageObject *)rediscover:(NSString *)identifier
{
    for (DUStorageObject *root in
             [_wrappedBackend discoverStorageObjects:NULL]) {
        DUStorageObject *found = [root objectForIdentifier:identifier];
        if (found != nil) {
            return found;
        }
    }
    return nil;
}

#pragma mark - Snapshots

- (NSArray<DUZFSSnapshot *> *)snapshotsOfVolume:(DUZFSVolume *)volume
                                          error:(NSError **)error
{
    DUProcessResult *result =
        [self read:@"zfs"
         arguments:@[ @"list", @"-H", @"-p", @"-d", @"1", @"-t", @"snapshot",
                      @"-s", @"createtxg", @"-o",
                      [DUZFSParser snapshotListColumns], volume.datasetName ]
             error:error];
    if (result == nil) {
        return nil;
    }
    NSError *failure = [self errorFromResult:result failure:
        NSLocalizedString(@"The snapshots could not be read.", nil)];
    if (failure != nil) {
        if (error != NULL) {
            *error = failure;
        }
        return nil;
    }
    return [DUZFSParser snapshotsFromList:result.standardOutput];
}

- (NSString *)folderOfSnapshot:(DUZFSSnapshot *)snapshot
                            of:(DUZFSVolume *)volume
{
    if (!volume.mounted || volume.mountPoint == nil) {
        return nil;
    }
    return [[volume.mountPoint
        stringByAppendingPathComponent:@".zfs/snapshot"]
        stringByAppendingPathComponent:snapshot.name];
}

@end
