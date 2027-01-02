/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

// Making pools and volumes: everything that writes a new file system.

#import "DUZFSStorageBackendPrivate.h"

#import <unistd.h>

#import "DUMountTable.h"
#import "DUParsing.h"
#import "DUPartitionPlan.h"
#import "DUStorageCapabilities.h"

// How long the kernel may take to create the node of a new partition.
static const NSTimeInterval kNodeWaitSeconds = 15.0;

// Filesystem the wrapped backend is asked for when a partition must stay blank:
// the Linux tools skip an empty type; gpart needs a type and newfs never runs
// for swap (the type is changed to freebsd-zfs afterwards).
static NSString *DUZFSBlankFilesystem(void)
{
#if defined(__linux__)
    return @"";
#else
    return @"swap";
#endif
}

static BOOL DUZFSIsZFSFormat(NSString *format)
{
    return [format isEqualToString:kDUZFSFormat] ||
        [format isEqualToString:kDUZFSEncryptedFormat];
}

@implementation DUZFSStorageBackend (Pools)

#pragma mark - Preparing disks

// Runs one asynchronous call of the wrapped backend and waits for it.
- (NSError *)await:(void (^)(void (^done)(NSError *error)))start
{
    NSCondition *condition = [[NSCondition alloc] init];
    __block BOOL finished = NO;
    __block NSError *result = nil;
    start(^(NSError *error) {
        [condition lock];
        result = error;
        finished = YES;
        [condition signal];
        [condition unlock];
    });
    [condition lock];
    while (!finished) {
        [condition wait];
    }
    [condition unlock];
    return result;
}

// The partitions of the disk once the system shows them, by position.
- (NSArray<DUPartition *> *)partitionsOf:(NSString *)identifier
                                   count:(NSUInteger)count
{
    NSDate *deadline =
        [NSDate dateWithTimeIntervalSinceNow:kNodeWaitSeconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSMutableArray<DUPartition *> *partitions = [NSMutableArray array];
        BOOL nodes = YES;
        for (DUStorageObject *child in
                 [self rediscover:identifier].children) {
            if ([child isKindOfClass:[DUPartition class]]) {
                [partitions addObject:(DUPartition *)child];
                nodes = nodes && [[NSFileManager defaultManager]
                                     fileExistsAtPath:child.backendPath];
            }
        }
        if (nodes && partitions.count == count) {
            [partitions sortUsingComparator:
                ^NSComparisonResult(DUPartition *a, DUPartition *b) {
                if (a.offsetBytes != b.offsetBytes) {
                    return a.offsetBytes < b.offsetBytes ? NSOrderedAscending
                                                         : NSOrderedDescending;
                }
                return [@(a.index) compare:@(b.index)];
            }];
            return partitions;
        }
        [NSThread sleepForTimeInterval:0.5];
    }
    return nil;
}

// Marks a partition as ZFS where the table has such a type of its own, and
// removes what older file systems left on it: zpool add never runs with -f and
// would refuse it.
- (NSError *)clearPartition:(DUPartition *)partition ofDisk:(NSString *)disk
{
#if !defined(__linux__)
    NSError *typed = [self run:@"gpart"
        arguments:@[ @"modify", @"-t", @"freebsd-zfs", @"-i",
                     [NSString stringWithFormat:@"%ld", (long)partition.index],
                     disk.lastPathComponent ]
          failure:NSLocalizedString(@"The partition type could not be set.",
                                    nil)];
    if (typed != nil) {
        return typed;
    }
#else
    (void)disk;
#endif
    // Fails where there is no old label, which is the usual case.
    NSError *ignored = [self run:@"zpool"
                       arguments:@[ @"labelclear", @"-f", partition.backendPath ]
                         failure:@""];
    (void)ignored;
#if defined(__linux__)
    return [self run:@"wipefs" arguments:@[ @"-a", partition.backendPath ]
             failure:NSLocalizedString(@"Old file system signatures could not "
                                       @"be removed.", nil)];
#else
    return nil;
#endif
}

- (NSString *)prepareObject:(DUStorageObject *)object name:(NSString *)name
                     cancel:(DUZFSCancel)cancel
                   progress:(DUZFSProgress)progress
                      error:(NSError **)error
{
    NSError *failure = [self refusalForObject:object];
    DUPartition *partition = nil;
    NSString *disk = nil;
    if (failure == nil && DUZFSIsCancelled(cancel)) {
        failure = DUZFSCancelledError();
    }
    if (failure == nil && [object isKindOfClass:[DUStorageDevice class]]) {
        DUPartitionPlan *plan = [DUPartitionPlan
            planForWholeDiskErase:object
                       filesystem:DUZFSBlankFilesystem()
                             name:name
                            error:&failure];
        if (plan != nil) {
            plan.cancelCheck = cancel;
            progress(0.1, NSLocalizedString(@"Writing the partition table...",
                                            nil));
            failure = [self await:^(void (^done)(NSError *)) {
                [self.wrappedBackend partitionDevice:object
                                            withPlan:plan
                                            progress:DUZFSSubProgress(
                                                progress, 0.1, 0.6)
                                          completion:done];
            }];
        }
        if (failure == nil) {
            partition =
                [self partitionsOf:object.identifier count:1].firstObject;
            disk = object.backendPath;
            if (partition == nil) {
                failure = DUErrorMake(DUErrorPartitionError,
                    NSLocalizedString(@"The new partition did not appear.",
                                      nil));
            }
        }
    } else if (failure == nil) {
        DUStorageObject *target = object;
        // A file system row stands for the partition that holds it.
        if ([target isKindOfClass:[DUStorageVolume class]] &&
            [target.parent isKindOfClass:[DUPartition class]]) {
            target = target.parent;
        }
        NSArray<NSString *> *nodes = [DUMountTable nodesOfObject:target];
        if ([DUMountTable mountsOfNodes:nodes
                                inTable:[DUMountTable currentMounts:NULL]]
                .count > 0) {
            progress(0.1, NSLocalizedString(@"Unmounting...", nil));
            failure = [self await:^(void (^done)(NSError *)) {
                [self.wrappedBackend unmountObject:target completion:done];
            }];
        }
        if (failure == nil && [target isKindOfClass:[DUPartition class]]) {
            partition = (DUPartition *)target;
            disk = target.parent.backendPath;
        } else if (failure == nil) {
            return target.backendPath;
        }
    }
    if (failure == nil && DUZFSIsCancelled(cancel)) {
        failure = DUZFSCancelledError();
    }
    if (failure == nil) {
        failure = [self clearPartition:partition ofDisk:disk];
    }
    if (failure != nil) {
        if (error != NULL) {
            *error = failure;
        }
        return nil;
    }
    progress(1.0, NSLocalizedString(@"The disk is ready.", nil));
    return partition.backendPath;
}

#pragma mark - Pools

// Names that stay with a disk when the kernel numbers the nodes differently.
- (NSString *)stableNameOfNode:(NSString *)node
{
#if defined(__linux__)
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *wanted = DUZFSCanonicalPath(node);
    for (NSString *directory in
             @[ @"/dev/disk/by-id", @"/dev/disk/by-partuuid" ]) {
        NSString *fallback = nil;
        for (NSString *entry in [[files contentsOfDirectoryAtPath:directory
                                                           error:NULL]
                 sortedArrayUsingSelector:@selector(compare:)]) {
            NSString *path =
                [directory stringByAppendingPathComponent:entry];
            if (![DUZFSCanonicalPath(path) isEqualToString:wanted]) {
                continue;
            }
            // World wide names say nothing to a person reading the log.
            if (![entry hasPrefix:@"wwn-"] && ![entry hasPrefix:@"nvme-eui"]) {
                return path;
            }
            fallback = path;
        }
        if (fallback != nil) {
            return fallback;
        }
    }
#endif
    return node;
}

// Whether mounting a volume at folder would hide nothing.
- (BOOL)folderIsFree:(NSString *)folder
{
    NSFileManager *files = [NSFileManager defaultManager];
    BOOL directory = NO;
    if (![files fileExistsAtPath:folder isDirectory:&directory]) {
        return YES;
    }
    for (DUMount *mount in [DUMountTable currentMounts:NULL]) {
        if ([mount.mountPoint isEqualToString:folder]) {
            return NO;
        }
    }
    return directory &&
        [files contentsOfDirectoryAtPath:folder error:NULL].count == 0;
}

// ZFS mounts over a folder in use without complaint, which hides what is in it.
- (NSError *)folderProblemForDataset:(NSString *)name
{
    DUProcessResult *result =
        [self read:@"zfs"
         arguments:@[ @"get", @"-H", @"-o", @"value", @"mountpoint",
                      [name stringByDeletingLastPathComponent] ]
             error:NULL];
    NSString *above = [DUParsing trimmedString:result.standardOutput];
    if (![above hasPrefix:@"/"]) {
        return nil;
    }
    NSString *folder =
        [above stringByAppendingPathComponent:name.lastPathComponent];
    if ([self folderIsFree:folder]) {
        return nil;
    }
    return DUErrorMake(DUErrorInvalidArgument, [NSString stringWithFormat:
        NSLocalizedString(@"There is already something at \"%@\". Choose "
                          @"another name.", nil), folder]);
}

// name, or "name 2" and so on, not used by any pool or folder.
- (NSString *)freePoolName:(NSString *)name error:(NSError **)error
{
    NSArray<DUZFSPool *> *pools = [self importedPools:error];
    if (pools == nil) {
        return nil;
    }
    NSMutableSet<NSString *> *taken =
        [NSMutableSet setWithArray:self.ejectedPoolNames];
    for (DUZFSPool *pool in pools) {
        [taken addObject:pool.poolName];
    }
    NSString *candidate = name;
    for (NSUInteger number = 2; [taken containsObject:candidate] ||
             ![self folderIsFree:[kDUZFSMediaDirectory
                                     stringByAppendingPathComponent:candidate]];
         number++) {
        candidate = [NSString stringWithFormat:@"%@ %lu", name,
                     (unsigned long)number];
    }
    return candidate;
}

static NSArray<NSString *> *DUZFSEncryptionOptions(void)
{
    return @[ @"-o", @"encryption=on", @"-o", @"keyformat=passphrase",
              @"-o", @"keylocation=prompt" ];
}

// The volume exists whether this works or not, so a failure must not read
// as if it had not been made.
- (NSError *)giveToUser:(NSString *)datasetName
{
    if (getuid() == 0) {
        return nil;
    }
    NSError *error = nil;
    DUProcessResult *result =
        [self read:@"zfs"
         arguments:@[ @"get", @"-H", @"-o", @"value", @"mountpoint",
                      datasetName ]
             error:&error];
    NSString *folder = [DUParsing trimmedString:result.standardOutput];
    if ([folder hasPrefix:@"/"]) {
        error = [self run:@"chown"
                arguments:@[ [NSString stringWithFormat:@"%u:%u", getuid(),
                                                       getgid()], folder ]
                  failure:@""];
    }
    if (error == nil) {
        return nil;
    }
    return DUErrorMake(error.code, [NSString stringWithFormat:
        NSLocalizedString(@"The volume \"%@\" was made, but it could not be "
                          @"given to you. Only an administrator can write to "
                          @"it.", nil), datasetName.lastPathComponent]);
}

- (NSString *)createPoolNamed:(NSString *)name layout:(NSString *)layout
                        nodes:(NSArray<NSString *> *)nodes
                     password:(NSString *)password
                        error:(NSError **)error
{
    NSError *failure = nil;
    NSString *pool = [self freePoolName:name error:&failure];
    if (pool == nil) {
        if (error != NULL) {
            *error = failure;
        }
        return nil;
    }
    NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithArray:@[
        @"create", @"-f", @"-o", @"ashift=12", @"-o", @"autoexpand=on",
        @"-o", @"autotrim=on", @"-O", @"canmount=off", @"-O",
        @"mountpoint=none",
        @"-O", @"compression=on", @"-O", @"atime=off" ]];
#if defined(__linux__)
    [arguments addObjectsFromArray:@[ @"-O", @"xattr=sa", @"-O",
                                      @"acltype=posixacl" ]];
#endif
    [arguments addObject:pool];
    if (![layout isEqualToString:kDUZFSLayoutStripe]) {
        [arguments addObject:layout];
    }
    for (NSString *node in nodes) {
        [arguments addObject:[self stableNameOfNode:node]];
    }
    failure = [self run:@"zpool" arguments:arguments
                failure:NSLocalizedString(@"The pool could not be made.", nil)];
    if (failure == nil) {
        // Set afterwards: creating refuses a folder that already has content,
        // which the media folder usually does.
        failure = [self run:@"zfs" arguments:@[ @"set",
            [@"mountpoint=" stringByAppendingString:kDUZFSMediaDirectory],
            pool ] failure:NSLocalizedString(@"The pool could not be made.",
                                             nil)];
        NSString *dataset = [NSString stringWithFormat:@"%@/%@", pool, pool];
        NSMutableArray<NSString *> *create =
            [NSMutableArray arrayWithObject:@"create"];
        if (password != nil) {
            [create addObjectsFromArray:DUZFSEncryptionOptions()];
        }
        [create addObject:dataset];
        failure = failure ?: [self run:@"zfs" arguments:create
            input:[password stringByAppendingString:@"\n"]
          failure:NSLocalizedString(@"The volume could not be made.", nil)];
        if (failure != nil) {
            // A pool without its volume is of no use to anybody.
            NSError *undo = [self run:@"zpool" arguments:@[ @"destroy", pool ]
                              failure:@""];
            if (undo != nil) {
                NSLog(@"Disk Utility: %@", undo.userInfo[kDUBackendDetailKey]);
            }
        } else {
            failure = [self giveToUser:dataset];
        }
    }
    if (failure != nil) {
        if (error != NULL) {
            *error = failure;
        }
        return nil;
    }
    return pool;
}

// Overwrites the free space of a new pool, which is all of it.
- (NSError *)zeroPool:(NSString *)name cancel:(DUZFSCancel)cancel
             progress:(DUZFSProgress)progress
{
    NSError *failure = [self run:@"zpool" arguments:@[ @"initialize", name ]
                         failure:NSLocalizedString(@"The disk could not be "
                                                   @"overwritten.", nil)];
    if (failure != nil) {
        return failure;
    }
    for (;;) {
        if (DUZFSIsCancelled(cancel)) {
            NSError *stop = [self run:@"zpool"
                            arguments:@[ @"initialize", @"-c", name ]
                              failure:NSLocalizedString(@"Overwriting could not "
                                                        @"be stopped.", nil)];
            return stop ?: DUZFSCancelledError();
        }
        NSError *readError = nil;
        DUProcessResult *status =
            [self read:@"zpool" arguments:@[ @"status", @"-i", name ]
                 error:&readError];
        if (status == nil || ![status exitedWithStatus:0]) {
            return readError ?: [self errorFromResult:status failure:
                NSLocalizedString(@"The progress could not be read.", nil)];
        }
        // "(12% initialized, started at ...)" until "completed at".
        double sum = 0;
        NSUInteger running = 0;
        for (NSString *line in
                 [status.standardOutput componentsSeparatedByString:@"\n"]) {
            NSRange percent = [line rangeOfString:@"% initialized"];
            if (percent.location == NSNotFound ||
                [line rangeOfString:@"completed at"].location != NSNotFound) {
                continue;
            }
            NSString *before = [line substringToIndex:percent.location];
            NSRange open = [before rangeOfString:@"("
                                         options:NSBackwardsSearch];
            sum += open.location == NSNotFound
                ? 0 : [before substringFromIndex:NSMaxRange(open)].doubleValue;
            running++;
        }
        if (running == 0) {
            return nil;
        }
        progress(sum / running / 100.0,
                 NSLocalizedString(@"Overwriting the disk with zeros...", nil));
        [NSThread sleepForTimeInterval:1.0];
    }
}

- (void)eraseAsZFSObject:(DUStorageObject *)object
                 options:(NSDictionary *)options
                progress:(DUZFSProgress)progress
              completion:(void (^)(NSError *error))completion
{
    DUZFSCancel cancel = options[@"duCancelCheck"];
    NSString *name = options[@"name"];
    BOOL encrypted = [options[kDUFormatIdentifierKey]
        isEqualToString:kDUZFSEncryptedFormat];
    NSString *password = encrypted ? options[kDUZFSPasswordKey] : nil;

    // Everything that can be refused is refused before anything is written.
    NSString *problem = [DUZFSAction problemWithName:name ?: @"" forPool:YES];
    if (problem == nil && encrypted) {
        problem = [DUZFSAction problemWithPassword:password ?: @""];
    }
    NSError *failure = [self missingToolsError];
    if (failure == nil && problem != nil) {
        failure = DUErrorMake(DUErrorInvalidArgument, problem);
    }
    if (failure == nil &&
        ![[self usableSizeProblem:object] isEqualToString:@""]) {
        failure = DUErrorMake(DUErrorInvalidArgument,
                              [self usableSizeProblem:object]);
    }
    NSString *node = nil;
    if (failure == nil) {
        node = [self prepareObject:object name:name cancel:cancel
                          progress:DUZFSSubProgress(progress, 0.0, 0.6)
                             error:&failure];
    }
    NSString *pool = nil;
    if (node != nil) {
        progress(0.65, NSLocalizedString(@"Creating the volume...", nil));
        pool = [self createPoolNamed:name layout:kDUZFSLayoutStripe
                               nodes:@[ node ] password:password
                               error:&failure];
    }
    if (pool != nil && [options[kDUEraseSecurityMethodKey]
            isEqualToString:kDUEraseMethodZerosKey]) {
        failure = [self zeroPool:pool cancel:cancel
                        progress:DUZFSSubProgress(progress, 0.7, 0.3)];
    }
    progress(1.0, failure == nil
        ? NSLocalizedString(@"Erase completed successfully.", nil)
        : NSLocalizedString(@"Erase failed.", nil));
    completion(failure);
}

// Empty when the object is big enough for a pool.
- (NSString *)usableSizeProblem:(DUStorageObject *)object
{
    unsigned long long size = 0;
    if ([object isKindOfClass:[DUStorageDevice class]]) {
        size = ((DUStorageDevice *)object).capacityBytes;
    } else if ([object isKindOfClass:[DUPartition class]]) {
        size = ((DUPartition *)object).sizeBytes;
    } else if ([object isKindOfClass:[DUStorageVolume class]]) {
        size = ((DUStorageVolume *)object).capacityBytes;
    }
    return size >= 64ULL * 1024 * 1024
        ? @"" : NSLocalizedString(@"ZFS needs at least 64 MB.", nil);
}

#pragma mark - Erasing a volume

// The properties the user set on the volume itself; they outlive an erase.
- (NSArray<NSString *> *)localSettingsOf:(NSString *)dataset
                                   error:(NSError **)error
{
    DUProcessResult *result =
        [self read:@"zfs"
         arguments:@[ @"get", @"-H", @"-p", @"-o", @"property,value,source",
                      @"quota,reservation,compression,mountpoint", dataset ]
             error:error];
    if (result == nil || ![result exitedWithStatus:0]) {
        if (error != NULL && result != nil) {
            *error = [self errorFromResult:result failure:
                NSLocalizedString(@"The volume could not be read.", nil)];
        }
        return nil;
    }
    NSMutableArray<NSString *> *settings = [NSMutableArray array];
    for (NSString *line in
             [result.standardOutput componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *fields = [line componentsSeparatedByString:@"\t"];
        if (fields.count == 3 && [fields[2] isEqualToString:@"local"]) {
            [settings addObject:[NSString stringWithFormat:@"%@=%@", fields[0],
                                                          fields[1]]];
        }
    }
    return settings;
}

- (NSError *)eraseVolume:(DUZFSVolume *)volume options:(NSDictionary *)options
                progress:(DUZFSProgress)progress
{
    NSString *format = options[kDUFormatIdentifierKey];
    NSString *name = options[@"name"] ?: volume.displayName;
    BOOL encrypted = [format isEqualToString:kDUZFSEncryptedFormat];
    NSString *password = encrypted ? options[kDUZFSPasswordKey] : nil;
    if (!DUZFSIsZFSFormat(format)) {
        return DUErrorMake(DUErrorUnsupportedOperation,
            NSLocalizedString(@"A volume of a pool can only be erased as ZFS.",
                              nil));
    }
    NSString *problem = [DUZFSAction problemWithName:name forPool:NO];
    if (problem == nil && encrypted) {
        problem = [DUZFSAction problemWithPassword:password ?: @""];
    }
    if (problem != nil) {
        return DUErrorMake(DUErrorInvalidArgument, problem);
    }

    NSError *error = nil;
    DUZFSPool *pool = [self freshPoolNamed:volume.poolName error:&error];
    if (pool == nil) {
        return error;
    }
    DUZFSVolume *current =
        (DUZFSVolume *)[pool objectForIdentifier:volume.identifier];
    if (current == nil || !current.capabilities.canErase) {
        return DUErrorMake(DUErrorUnsupportedOperation,
            NSLocalizedString(@"This volume cannot be erased.", nil));
    }
    NSString *dataset = current.datasetName;
    NSString *refusal = [self cloneProblemBelow:dataset error:&error];
    if (refusal != nil) {
        return DUErrorMake(DUErrorDeviceBusy, refusal);
    }
    NSArray<NSString *> *settings =
        error == nil ? [self localSettingsOf:dataset error:&error] : nil;
    if (settings == nil) {
        return error;
    }
    NSString *parent = [dataset stringByDeletingLastPathComponent];
    NSString *replacement =
        [parent stringByAppendingPathComponent:name];
    if (![replacement isEqualToString:dataset]) {
        if ([self datasetExists:replacement]) {
            return DUErrorMake(DUErrorInvalidArgument, NSLocalizedString(
                @"There already is a volume of this name.", nil));
        }
        error = [self folderProblemForDataset:replacement];
        if (error != nil) {
            return error;
        }
    }

    progress(0.2, NSLocalizedString(@"Removing the volume...", nil));
    error = [self unmountVolume:dataset inPool:pool];
    if (error == nil) {
        error = [self run:@"zfs" arguments:@[ @"destroy", @"-r", dataset ]
                  failure:NSLocalizedString(@"The volume could not be erased.",
                                            nil)];
    }
    if (error != nil) {
        return error;
    }

    progress(0.6, NSLocalizedString(@"Creating the volume...", nil));
    NSMutableArray<NSString *> *arguments =
        [NSMutableArray arrayWithObject:@"create"];
    if (password != nil) {
        [arguments addObjectsFromArray:@[ @"-o", @"encryption=on", @"-o",
            @"keyformat=passphrase", @"-o", @"keylocation=prompt" ]];
    }
    for (NSString *setting in settings) {
        [arguments addObject:@"-o"];
        [arguments addObject:setting];
    }
    [arguments addObject:replacement];
    error = [self run:@"zfs" arguments:arguments
                input:[password stringByAppendingString:@"\n"]
              failure:NSLocalizedString(@"The new volume could not be made.",
                                        nil)];
    return error ?: [self giveToUser:replacement];
}

- (BOOL)datasetExists:(NSString *)name
{
    DUProcessResult *result =
        [self read:@"zfs" arguments:@[ @"list", @"-H", @"-o", @"name", name ]
             error:NULL];
    return [result exitedWithStatus:0];
}

// A sentence naming the copies that keep dataset or a volume in it from being
// removed, nil when there are none.
- (NSString *)cloneProblemBelow:(NSString *)dataset error:(NSError **)error
{
    DUProcessResult *result =
        [self read:@"zfs"
         arguments:@[ @"list", @"-H", @"-p", @"-r", @"-t", @"snapshot", @"-o",
                      @"name,clones", dataset ]
             error:error];
    if (result == nil) {
        return nil;
    }
    NSMutableArray<NSString *> *clones = [NSMutableArray array];
    for (NSString *line in
             [result.standardOutput componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *fields = [line componentsSeparatedByString:@"\t"];
        if (fields.count == 2 && ![fields[1] isEqualToString:@"-"] &&
            fields[1].length > 0) {
            [clones addObjectsFromArray:
                [fields[1] componentsSeparatedByString:@","]];
        }
    }
    return clones.count == 0 ? nil : [NSString stringWithFormat:
        NSLocalizedString(@"Other volumes were made from snapshots of this one "
                          @"and depend on it: %@. Delete them first.", nil),
        [clones componentsJoinedByString:@", "]];
}

#pragma mark - Erase and partition

- (void)eraseAsked:(DUStorageObject *)object
            options:(NSDictionary *)options
           progress:(DUZFSProgress)progress
         completion:(void (^)(NSError *error))completion
{
    [self spawn:^{
        if ([object isKindOfClass:[DUZFSVolume class]]) {
            completion([self eraseVolume:(DUZFSVolume *)object options:options
                                progress:progress]);
        } else if ([object isKindOfClass:[DUZFSPool class]]) {
            completion(DUErrorMake(DUErrorUnsupportedOperation,
                NSLocalizedString(@"Delete a pool instead of erasing it.",
                                  nil)));
        } else if (DUZFSIsZFSFormat(options[kDUFormatIdentifierKey])) {
            [self eraseAsZFSObject:object options:options progress:progress
                        completion:completion];
        } else {
            NSError *refusal = [self refusalForObject:object];
            if (refusal != nil) {
                completion(refusal);
                return;
            }
            [self.wrappedBackend eraseObject:object options:options
                                    progress:progress completion:completion];
        }
    }];
}

- (void)partitionAsked:(DUStorageObject *)device
               withPlan:(DUPartitionPlan *)plan
               progress:(DUZFSProgress)progress
             completion:(void (^)(NSError *error))completion
{
    [self spawn:^{
        NSError *failure = [self refusalForObject:device];
        NSMutableArray<DUPartition *> *pools = [NSMutableArray array];
        NSMutableDictionary<NSNumber *, NSString *> *names =
            [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < plan.entries.count && failure == nil; i++) {
            DUPartition *entry = plan.entries[i];
            if (!DUZFSIsZFSFormat(entry.filesystemType)) {
                continue;
            }
            if ([entry.filesystemType
                    isEqualToString:kDUZFSEncryptedFormat]) {
                failure = DUErrorMake(DUErrorInvalidArgument,
                    NSLocalizedString(@"An encrypted volume needs a password. "
                                      @"Partition first, then erase the "
                                      @"partition as ZFS (Encrypted).", nil));
                break;
            }
            NSString *problem = [DUZFSAction
                problemWithName:entry.name ?: @"" forPool:YES];
            if (problem != nil) {
                failure = DUErrorMake(DUErrorInvalidArgument, problem);
            } else if (entry.sizeBytes < 64ULL * 1024 * 1024) {
                failure = DUErrorMake(DUErrorInvalidArgument,
                    NSLocalizedString(@"ZFS needs at least 64 MB.", nil));
            }
            [pools addObject:entry];
            names[@(i)] = entry.name;
        }
        if (failure == nil && names.count > 0) {
            failure = [self missingToolsError];
        }
        if (failure != nil) {
            completion(failure);
            return;
        }
        if (names.count == 0) {
            [self.wrappedBackend partitionDevice:device withPlan:plan
                                        progress:progress
                                      completion:completion];
            return;
        }

        DUPartitionPlan *blank =
            [plan planWithFilesystem:DUZFSBlankFilesystem()
                        inPlaceOfAny:@[ kDUZFSFormat ]];
        failure = [self await:^(void (^done)(NSError *)) {
            [self.wrappedBackend partitionDevice:device withPlan:blank
                progress:DUZFSSubProgress(progress, 0.0, 0.6)
              completion:done];
        }];
        NSArray<DUPartition *> *partitions = nil;
        if (failure == nil) {
            partitions = [self partitionsOf:device.identifier
                                      count:plan.entries.count];
            if (partitions == nil) {
                failure = DUErrorMake(DUErrorPartitionError,
                    NSLocalizedString(@"The new partition did not appear.",
                                      nil));
            }
        }
        double done = 0;
        for (NSNumber *index in
                 [names.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            if (failure != nil) {
                break;
            }
            if (DUZFSIsCancelled(plan.cancelCheck)) {
                failure = DUZFSCancelledError();
                break;
            }
            progress(0.6 + 0.4 * done / names.count,
                     NSLocalizedString(@"Creating the volume...", nil));
            DUPartition *partition = partitions[index.unsignedIntegerValue];
            failure = [self clearPartition:partition ofDisk:device.backendPath];
            if (failure == nil) {
                [self createPoolNamed:names[index] layout:kDUZFSLayoutStripe
                                nodes:@[ partition.backendPath ] password:nil
                                error:&failure];
            }
            done++;
        }
        progress(1.0, failure == nil
            ? NSLocalizedString(@"Partitioning completed.", nil)
            : NSLocalizedString(@"Partitioning failed.", nil));
        completion(failure);
    }];
}

@end
