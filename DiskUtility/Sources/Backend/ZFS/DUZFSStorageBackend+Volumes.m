/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

// Using what is there: mount, unmount, eject, restore, check and repair.

#import "DUZFSStorageBackendPrivate.h"

#import "DUAuthorizationManager.h"
#import "DUMountTable.h"
#import "DUParsing.h"
#import "DUStorageCapabilities.h"
#import "DUWorkspaceNotifier.h"

static NSString *const kWillUnmount = @"NSWorkspaceWillUnmountNotification";
static NSString *const kDidUnmount = @"NSWorkspaceDidUnmountNotification";

static NSArray<DUZFSVolume *> *DUZFSVolumesOf(DUZFSPool *pool)
{
    NSMutableArray<DUZFSVolume *> *volumes = [NSMutableArray array];
    for (DUStorageObject *object in [pool flattenObjects]) {
        if ([object isKindOfClass:[DUZFSVolume class]]) {
            [volumes addObject:(DUZFSVolume *)object];
        }
    }
    return volumes;
}

static BOOL DUZFSIsWithin(NSString *name, NSString *parent)
{
    return [name isEqualToString:parent] ||
        [name hasPrefix:[parent stringByAppendingString:@"/"]];
}

@implementation DUZFSStorageBackend (Volumes)

#pragma mark - State

// Names are reused, guids are not.
- (DUZFSPool *)importedPoolWithGUID:(NSString *)guid
{
    for (DUZFSPool *pool in [self importedPools:NULL]) {
        if ([pool.guid isEqualToString:guid]) {
            return pool;
        }
    }
    return nil;
}

// NO also when it cannot be told.
- (BOOL)poolIsGone:(NSString *)guid
{
    NSError *error = nil;
    NSArray<DUZFSPool *> *pools = [self importedPools:&error];
    if (pools == nil) {
        return NO;
    }
    for (DUZFSPool *pool in pools) {
        if ([pool.guid isEqualToString:guid]) {
            return NO;
        }
    }
    return YES;
}

#pragma mark - Mounting

- (NSError *)mountDataset:(NSString *)name mountPoint:(NSString **)mountPoint
{
    NSError *failure = [self run:@"zfs" arguments:@[ @"mount", name ]
        failure:NSLocalizedString(@"The volume could not be mounted.", nil)];
    if (failure == nil && mountPoint != NULL) {
        DUProcessResult *result =
            [self read:@"zfs"
             arguments:@[ @"get", @"-H", @"-o", @"value", @"mountpoint", name ]
                 error:NULL];
        *mountPoint = [DUParsing trimmedString:result.standardOutput];
    }
    return failure;
}

- (NSError *)importPool:(DUZFSPool *)pool mountPoint:(NSString **)mountPoint
{
    return [self importPool:pool mounting:YES mountPoint:mountPoint];
}

- (NSError *)importPool:(DUZFSPool *)pool mounting:(BOOL)mounting
             mountPoint:(NSString **)mountPoint
{
    NSMutableArray<NSString *> *arguments =
        [NSMutableArray arrayWithObject:@"import"];
    if (self.takeOverPools) {
        [arguments addObject:@"-f"];
        self.takeOverPools = NO;
    }
    if (!mounting) {
        [arguments addObject:@"-N"];
    }
    // Only the disks the pool was found on: a scan of everything takes long and
    // misses some kinds of disks.
    for (NSString *node in pool.devicePaths) {
        [arguments addObject:@"-d"];
        [arguments addObject:node];
    }
    [arguments addObject:pool.guid];

    NSError *error = nil;
    DUProcessResult *result = [self privileged:@"zpool" arguments:arguments
                                         input:nil error:&error];
    if (result == nil) {
        return error;
    }
    NSString *text = result.standardError ?: @"";
    if (![result exitedWithStatus:0] &&
        [self importedPoolWithGUID:pool.guid] == nil &&
        ([text rangeOfString:@"another system"].location != NSNotFound ||
         [text rangeOfString:@"use '-f'"].location != NSNotFound)) {
        return [NSError errorWithDomain:DUStorageErrorDomain
                                   code:DUErrorDeviceBusy
                               userInfo:@{
            NSLocalizedDescriptionKey : [NSString stringWithFormat:
                NSLocalizedString(@"The pool \"%@\" was last used by another "
                                  @"system.", nil), pool.poolName],
            kDUBackendDetailKey : [DUParsing trimmedString:text] ?: @"",
            @"DUZFSNeedsForce" : @YES,
        }];
    }
    NSError *failure = [self errorFromResult:result failure:
        NSLocalizedString(@"The pool could not be mounted.", nil)];
    // The system may have mounted it itself meanwhile.
    if (failure != nil && [self importedPoolWithGUID:pool.guid] != nil) {
        failure = nil;
    }
    if (failure == nil && mountPoint != NULL) {
        for (DUZFSVolume *volume in
                 DUZFSVolumesOf([self importedPoolWithGUID:pool.guid])) {
            if (volume.mounted) {
                *mountPoint = volume.mountPoint;
                break;
            }
        }
    }
    return failure;
}

// A partition whose pool could not be told without administrator rights.
- (DUZFSPool *)ejectedPoolOnNode:(NSString *)node error:(NSError **)error
{
    DUProcessResult *result =
        [self privileged:@"zpool" arguments:@[ @"import", @"-d", node ]
                   input:nil error:error];
    if (result == nil) {
        return nil;
    }
    DUZFSPool *pool = [DUZFSParser
        importablePoolsFromList:result.standardOutput].firstObject;
    if (pool == nil) {
        if (error != NULL) {
            *error = DUErrorMake(DUErrorMountError,
                NSLocalizedString(@"There is no pool on this disk that could "
                                  @"be mounted.", nil));
        }
        return nil;
    }
    DUZFSDisk *disk = [[DUZFSDisk alloc] init];
    disk.kind = @"disk";
    disk.devicePath = node;
    pool.disks = @[ disk ];
    return pool;
}

- (NSError *)importPoolOnNode:(NSString *)node
                   mountPoint:(NSString **)mountPoint
{
    NSError *error = nil;
    DUZFSPool *pool = [self ejectedPoolOnNode:node error:&error];
    return pool == nil ? error : [self importPool:pool mountPoint:mountPoint];
}

// Every partition of a disk that can be, the way plugging it in would. One
// that fails does not keep the others from being mounted.
- (NSError *)mountPartsOfDisk:(DUStorageObject *)disk
                   mountPoint:(NSString **)mountPoint
{
    NSError *first = nil;
    for (DUStorageObject *part in disk.children) {
        if (!part.capabilities.canMount) {
            continue;
        }
        __block NSString *where = nil;
        NSError *error = [self await:^(void (^done)(NSError *)) {
            [self mountAsked:part
                  completion:^(NSError *failure, NSString *folder) {
                where = folder;
                done(failure);
            }];
        }];
        first = first ?: error;
        *mountPoint = *mountPoint ?: where;
    }
    return first;
}

- (void)mountAsked:(DUStorageObject *)object
          completion:(void (^)(NSError *error, NSString *mountPoint))completion
{
    DUZFSPool *pool = [DUZFSPool poolBehindObject:object];
    if (pool == nil && [self hasPoolPartition:object]) {
        [self spawn:^{
            NSString *mountPoint = nil;
            NSError *error = [self mountPartsOfDisk:object
                                         mountPoint:&mountPoint];
            completion(error, mountPoint);
        }];
        return;
    }
    if (pool == nil && !DUZFSIsZFSPartition(object) &&
        ![self.unidentifiedIdentifiers containsObject:object.identifier]) {
        [self.wrappedBackend mountObject:object completion:completion];
        return;
    }
    [self spawn:^{
        NSString *mountPoint = nil;
        NSError *error = nil;
        if (pool == nil) {
            error = [self refusalForObject:object]
                ?: [self importPoolOnNode:object.backendPath
                               mountPoint:&mountPoint];
        } else if (!pool.imported) {
            error = [self importPool:pool mountPoint:&mountPoint];
        } else if ([object isKindOfClass:[DUZFSVolume class]]) {
            DUZFSVolume *volume = (DUZFSVolume *)object;
            if (volume.locked) {
                error = [NSError errorWithDomain:DUStorageErrorDomain
                                            code:DUErrorPermissionDenied
                                        userInfo:@{
                    NSLocalizedDescriptionKey : NSLocalizedString(
                        @"The volume is locked. Unlock it first.", nil),
                    @"DUZFSLocked" : @YES,
                }];
            } else {
                error = [self mountDataset:volume.datasetName
                                mountPoint:&mountPoint];
            }
        } else {
            for (DUZFSVolume *volume in DUZFSVolumesOf(pool)) {
                if (error == nil && volume.capabilities.canMount &&
                    !volume.locked) {
                    NSString *where = nil;
                    error = [self mountDataset:volume.datasetName
                                    mountPoint:&where];
                    mountPoint = mountPoint ?: where;
                }
            }
        }
        completion(error, error == nil ? mountPoint : nil);
    }];
}

#pragma mark - Unmounting

- (void)removeEmptyFolders:(NSArray<NSString *> *)folders
{
    NSMutableSet<NSString *> *candidates = [NSMutableSet set];
    NSString *media = [kDUZFSMediaDirectory stringByAppendingString:@"/"];
    for (NSString *folder in folders) {
        // The folders zfs made for groups on the way are ours too.
        for (NSString *path = folder; [path hasPrefix:media];
             path = [path stringByDeletingLastPathComponent]) {
            [candidates addObject:path];
        }
    }
    NSArray<NSString *> *deepestFirst = [[candidates allObjects]
        sortedArrayUsingComparator:
            ^NSComparisonResult(NSString *a, NSString *b) {
        return [@(b.length) compare:@(a.length)];
    }];
    NSFileManager *files = [NSFileManager defaultManager];
    for (NSString *folder in deepestFirst) {
        NSArray *content = [files contentsOfDirectoryAtPath:folder error:NULL];
        if (content != nil && content.count == 0) {
            // rmdir, which never removes what has something in it.
            NSError *error = [self run:@"rmdir" arguments:@[ folder ]
                               failure:@""];
            if (error != nil) {
                NSLog(@"Disk Utility: %@",
                      error.userInfo[kDUBackendDetailKey]);
            }
        }
    }
}

- (NSError *)unmountVolume:(NSString *)datasetName inPool:(DUZFSPool *)pool
{
    NSArray<DUZFSVolume *> *volumes = DUZFSVolumesOf(pool);
    NSMutableArray<DUZFSVolume *> *targets = [NSMutableArray array];
    for (DUZFSVolume *volume in volumes) {
        if (volume.mounted &&
            DUZFSIsWithin(volume.datasetName, datasetName)) {
            [targets addObject:volume];
        }
    }
    // Volumes mounted inside a folder go first, whatever their place in the
    // pool is.
    for (DUZFSVolume *volume in volumes) {
        for (DUZFSVolume *target in [targets copy]) {
            if (volume.mounted && ![targets containsObject:volume] &&
                DUZFSIsWithin(volume.mountPoint, target.mountPoint)) {
                [targets addObject:volume];
            }
        }
    }
    for (DUZFSVolume *volume in targets) {
        if (volume.systemVolume) {
            return DUErrorMake(DUErrorUnsupportedOperation,
                NSLocalizedString(@"The running system needs this volume.",
                                  nil));
        }
    }
    [targets sortUsingComparator:
        ^NSComparisonResult(DUZFSVolume *a, DUZFSVolume *b) {
        return [@(b.mountPoint.length) compare:@(a.mountPoint.length)];
    }];
    for (DUZFSVolume *volume in targets) {
        [DUWorkspaceNotifier postUnmountNotification:kWillUnmount
                                          mountPoint:volume.mountPoint];
        NSError *error = [self run:@"zfs"
            arguments:@[ @"unmount", volume.datasetName ]
              failure:NSLocalizedString(@"The volume could not be unmounted.",
                                        nil)];
        if (error != nil) {
            return error;
        }
        [DUWorkspaceNotifier postUnmountNotification:kDidUnmount
                                          mountPoint:volume.mountPoint];
    }
    return nil;
}

// Unmounted first, one by one: NextBSD's zfs waits for itself for ever when
// one command has to move two mounts.
- (NSError *)renameVolume:(NSString *)datasetName to:(NSString *)renamed
                   inPool:(DUZFSPool *)pool
{
    NSMutableArray<NSString *> *mounted = [NSMutableArray array];
    for (DUZFSVolume *volume in DUZFSVolumesOf(pool)) {
        if (volume.mounted &&
            DUZFSIsWithin(volume.datasetName, datasetName)) {
            [mounted addObject:volume.datasetName];
        }
    }
    [mounted sortUsingComparator:
        ^NSComparisonResult(NSString *a, NSString *b) {
        return [@(a.length) compare:@(b.length)];
    }];
    NSError *error = [self unmountVolume:datasetName inPool:pool];
    if (error == nil) {
        error = [self run:@"zfs"
                arguments:@[ @"rename", datasetName, renamed ]
                  failure:NSLocalizedString(@"The volume could not be renamed.",
                                            nil)];
    }
    // Back where they were, under whichever name they have now.
    NSString *now = error == nil ? renamed : datasetName;
    for (NSString *name in mounted) {
        NSString *current = [now stringByAppendingString:
            [name substringFromIndex:datasetName.length]];
        NSString *mountPoint = nil;
        NSError *again = [self mountDataset:current mountPoint:&mountPoint];
        error = error ?: again;
    }
    return error;
}

- (NSError *)exportPool:(NSString *)poolName
{
    NSError *error = nil;
    DUZFSPool *pool = [self freshPoolNamed:poolName error:&error];
    if (pool == nil) {
        return error;
    }
    if (pool.holdsRunningSystem) {
        return DUErrorMake(DUErrorUnsupportedOperation,
            NSLocalizedString(@"The running system is on this pool.", nil));
    }
    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    for (DUZFSVolume *volume in DUZFSVolumesOf(pool)) {
        if (volume.mounted) {
            [folders addObject:volume.mountPoint];
            [DUWorkspaceNotifier postUnmountNotification:kWillUnmount
                                              mountPoint:volume.mountPoint];
        }
    }
    error = [self run:@"zpool" arguments:@[ @"export", poolName ]
              failure:NSLocalizedString(@"The pool could not be ejected.",
                                        nil)];
    // The system may have ejected it itself meanwhile, which is all we want.
    if (error != nil && ![self poolIsGone:pool.guid]) {
        return error;
    }
    for (NSString *folder in folders) {
        [DUWorkspaceNotifier postUnmountNotification:kDidUnmount
                                          mountPoint:folder];
    }
    [self removeEmptyFolders:folders];
    return nil;
}

// Ejects the pools that have a disk in object or around it.
- (NSError *)exportPoolsUsing:(DUStorageObject *)object
{
    NSError *error = nil;
    NSArray<DUZFSPool *> *pools = [self importedPools:&error];
    if (pools == nil) {
        return error;
    }
    DUStorageObject *root = object;
    while (root.parent != nil) {
        root = root.parent;
    }
    for (DUZFSPool *pool in [self poolsUsing:root inPools:pools]) {
        error = [self exportPool:pool.poolName];
        if (error != nil) {
            return error;
        }
    }
    return nil;
}

- (void)unmountAsked:(DUStorageObject *)object
           completion:(void (^)(NSError *error))completion
{
    DUZFSPool *pool = [DUZFSPool poolBehindObject:object];
    [self spawn:^{
        if (pool != nil && [object isKindOfClass:[DUZFSVolume class]]) {
            NSError *error = nil;
            DUZFSPool *fresh = [self freshPoolNamed:pool.poolName
                                              error:&error];
            completion(fresh == nil ? error : [self unmountVolume:
                ((DUZFSVolume *)object).datasetName inPool:fresh]);
        } else if (pool != nil) {
            completion([self exportPool:pool.poolName]);
        } else {
            NSError *error = [self exportPoolsUsing:object];
            NSArray<NSString *> *nodes = [DUMountTable nodesOfObject:object];
            if (error == nil && [DUMountTable
                    mountsOfNodes:nodes
                          inTable:[DUMountTable currentMounts:NULL]].count > 0) {
                [self.wrappedBackend unmountObject:object
                                        completion:completion];
                return;
            }
            // Without a pool the wrapped backend says why nothing happens.
            if (error == nil &&
                ![self.usedIdentifiers containsObject:object.identifier]) {
                [self.wrappedBackend unmountObject:object
                                        completion:completion];
                return;
            }
            completion(error);
        }
    }];
}

- (void)ejectAsked:(DUStorageObject *)object
         completion:(void (^)(NSError *error))completion
{
    DUZFSPool *pool = [DUZFSPool poolOfObject:object];
    [self spawn:^{
        if ([object isKindOfClass:[DUZFSPool class]]) {
            completion([self exportPool:pool.poolName]);
        } else if (pool != nil) {
            completion(DUErrorMake(DUErrorUnsupportedOperation,
                NSLocalizedString(@"Eject the pool of this volume instead.",
                                  nil)));
        } else {
            NSError *error = [self exportPoolsUsing:object];
            if (error != nil) {
                completion(error);
                return;
            }
            [self.wrappedBackend ejectObject:object completion:completion];
        }
    }];
}

#pragma mark - Restore

// A pipe from zfs send into zfs receive, both with administrator rights.
- (NSError *)sendSnapshot:(NSString *)snapshot to:(NSString *)dataset
                     size:(unsigned long long)size cancel:(DUZFSCancel)cancel
                 progress:(DUZFSProgress)progress
{
    NSString *zfs = [DUProcessRunner executablePathForName:@"zfs"];
    DUAuthorizationManager *authorization =
        [DUAuthorizationManager sharedManager];
    NSTask *send = [[NSTask alloc] init];
    NSTask *receive = [[NSTask alloc] init];
    NSArray<NSTask *> *tasks = @[ send, receive ];
    NSArray<NSArray<NSString *> *> *commands = @[
        @[ @"send", @"-v", @"-P", snapshot ], @[ @"receive", dataset ] ];
    NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:
        [NSProcessInfo processInfo].environment];
    environment[@"LC_ALL"] = @"C";
    for (NSUInteger i = 0; i < 2; i++) {
        NSString *launch = nil;
        NSArray<NSString *> *arguments = nil;
        NSError *error = nil;
        if (![authorization resolveLaunch:zfs toolArguments:commands[i]
                            launchPathOut:&launch argumentsOut:&arguments
                                    error:&error]) {
            return error;
        }
        tasks[i].launchPath = launch;
        tasks[i].arguments = arguments;
        tasks[i].environment = environment;
    }
    NSPipe *data = [NSPipe pipe];
    NSPipe *report = [NSPipe pipe];
    NSPipe *complaint = [NSPipe pipe];
    send.standardOutput = data;
    send.standardError = report;
    receive.standardInput = data;
    receive.standardError = complaint;

    __block double sent = 0;
    __block NSString *sendErrors = @"";
    __block NSString *receiveErrors = @"";
    NSLock *lock = [[NSLock alloc] init];
    NSCondition *readers = [[NSCondition alloc] init];
    __block NSUInteger finished = 0;
    @try {
        [receive launch];
        [send launch];
    } @catch (NSException *exception) {
        [receive terminate];
        return DUErrorMake(DUErrorRestoreFailed, exception.reason);
    }
    // Lines "HH:MM:SS <bytes> <snapshot>" once a second, then the errors.
    [self spawn:^{
        NSMutableString *other = [NSMutableString string];
        NSMutableString *pending = [NSMutableString string];
        NSData *chunk = nil;
        while ((chunk = [report.fileHandleForReading availableData]).length) {
            NSString *text = [[NSString alloc] initWithData:chunk
                                          encoding:NSUTF8StringEncoding];
            [pending appendString:text ?: @""];
            NSArray<NSString *> *lines =
                [pending componentsSeparatedByString:@"\n"];
            for (NSUInteger i = 0; i + 1 < lines.count; i++) {
                NSArray<NSString *> *fields =
                    [lines[i] componentsSeparatedByString:@"\t"];
                if (fields.count == 3 &&
                    [fields[0] rangeOfString:@":"].location != NSNotFound) {
                    [lock lock];
                    sent = fields[1].doubleValue;
                    [lock unlock];
                } else if ([lines[i] hasPrefix:@"cannot"]) {
                    [other appendFormat:@"%@\n", lines[i]];
                }
            }
            [pending setString:lines.lastObject];
        }
        [readers lock];
        sendErrors = [other stringByAppendingString:pending];
        finished++;
        [readers signal];
        [readers unlock];
    }];
    [self spawn:^{
        NSData *all = [complaint.fileHandleForReading readDataToEndOfFile];
        [readers lock];
        receiveErrors = [[NSString alloc] initWithData:all
                              encoding:NSUTF8StringEncoding] ?: @"";
        finished++;
        [readers signal];
        [readers unlock];
    }];

    BOOL cancelled = NO;
    while (send.isRunning || receive.isRunning) {
        if (!cancelled && DUZFSIsCancelled(cancel)) {
            cancelled = YES;
            for (NSTask *task in tasks) {
                if (!task.isRunning) {
                    continue;
                }
                if ([DUAuthorizationManager elevated]) {
                    [task terminate];
                } else {
                    // sudo does not pass the signal on to the tool.
                    NSError *error = [self run:@"pkill"
                        arguments:@[ @"-TERM", @"-P",
                            [NSString stringWithFormat:@"%d",
                                              task.processIdentifier] ]
                          failure:@""];
                    (void)error;
                }
            }
        }
        [lock lock];
        double so_far = sent;
        [lock unlock];
        progress(size > 0 ? MIN(1.0, so_far / size) : 0,
                 NSLocalizedString(@"Copying...", nil));
        [NSThread sleepForTimeInterval:0.5];
    }
    [send waitUntilExit];
    [receive waitUntilExit];
    [readers lock];
    while (finished < 2) {
        [readers wait];
    }
    [readers unlock];
    if (cancelled) {
        return DUZFSCancelledError();
    }
    if (send.terminationStatus == 0 && receive.terminationStatus == 0) {
        return nil;
    }
    return [NSError errorWithDomain:DUStorageErrorDomain
                               code:DUErrorRestoreFailed
                           userInfo:@{
        NSLocalizedDescriptionKey :
            NSLocalizedString(@"The volume could not be copied.", nil),
        kDUBackendDetailKey : [DUParsing trimmedString:
            [sendErrors stringByAppendingString:receiveErrors]] ?: @"",
    }];
}

- (NSError *)restoreVolume:(DUZFSVolume *)source to:(DUStorageObject *)destination
                    cancel:(DUZFSCancel)cancel progress:(DUZFSProgress)progress
{
    NSError *error = nil;
    NSArray<DUZFSPool *> *pools = [self importedPools:&error];
    if (pools == nil) {
        return error;
    }
    DUZFSVolume *from = nil;
    DUStorageObject *to = nil;
    for (DUZFSPool *pool in pools) {
        from = from ?: (DUZFSVolume *)[pool objectForIdentifier:source.identifier];
        to = to ?: [pool objectForIdentifier:destination.identifier];
    }
    if (from == nil || to == nil) {
        return DUErrorMake(DUErrorDeviceNotFound,
            NSLocalizedString(@"The volume is no longer there.", nil));
    }
    if (from.virtualDisk) {
        return DUErrorMake(DUErrorUnsupportedOperation,
            NSLocalizedString(@"A virtual disk cannot be copied here.", nil));
    }
    if (from.locked) {
        return DUErrorMake(DUErrorPermissionDenied,
            NSLocalizedString(@"Unlock the volume before copying it.", nil));
    }
    DUZFSPool *targetPool = [DUZFSPool poolOfObject:to];
    if (targetPool.readOnly) {
        return DUErrorMake(DUErrorUnsupportedOperation,
            NSLocalizedString(@"This pool cannot be written to.", nil));
    }

    BOOL replacing = [to isKindOfClass:[DUZFSVolume class]];
    NSString *old = nil;
    NSString *target = nil;
    NSArray<NSString *> *settings = @[];
    if (replacing) {
        DUZFSVolume *volume = (DUZFSVolume *)to;
        old = volume.datasetName;
        if (!volume.capabilities.canErase) {
            return DUErrorMake(DUErrorUnsupportedOperation,
                NSLocalizedString(@"This volume cannot be replaced.", nil));
        }
        if (DUZFSIsWithin(old, from.datasetName) ||
            DUZFSIsWithin(from.datasetName, old)) {
            return DUErrorMake(DUErrorInvalidArgument,
                NSLocalizedString(@"A volume cannot be restored onto itself or "
                                  @"a volume inside it.", nil));
        }
        NSString *refusal = [self cloneProblemBelow:old error:&error];
        if (refusal != nil) {
            return DUErrorMake(DUErrorDeviceBusy, refusal);
        }
        settings = error == nil ? [self localSettingsOf:old error:&error]
                                : nil;
        if (settings == nil) {
            return error;
        }
        target = [old stringByAppendingString:@"-restoring"];
    } else {
        NSString *base = [targetPool.poolName stringByAppendingPathComponent:
            from.datasetName.lastPathComponent];
        target = base;
        for (int number = 2; [self datasetExists:target] ||
                 [self folderProblemForDataset:target] != nil; number++) {
            target = [NSString stringWithFormat:@"%@ %d", base, number];
        }
    }

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *tag = [@"restore-" stringByAppendingString:
                        [formatter stringFromDate:[NSDate date]]];
    NSString *snapshot = [NSString stringWithFormat:@"%@@%@",
                          from.datasetName, tag];
    // Both sides of the pipe must not ask for the password at once.
    if (![DUAuthorizationManager elevated]) {
        error = [self run:@"true" arguments:@[]
                  failure:NSLocalizedString(@"Administrator authorization was "
                                            @"refused", nil)];
        if (error != nil) {
            return error;
        }
    }
    error = [self run:@"zfs" arguments:@[ @"snapshot", snapshot ]
              failure:NSLocalizedString(@"The snapshot could not be taken.",
                                        nil)];
    if (error != nil) {
        return error;
    }

    unsigned long long size = 0;
    DUProcessResult *estimate =
        [self privileged:@"zfs"
               arguments:@[ @"send", @"-n", @"-v", @"-P", snapshot ]
                   input:nil error:&error];
    for (NSString *line in
             [[estimate.standardOutput ?: @""
                 stringByAppendingString:estimate.standardError ?: @""]
                 componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"size"]) {
            size = strtoull([[line substringFromIndex:4] stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]].UTF8String, NULL, 10);
        }
    }
    error = [self sendSnapshot:snapshot to:target size:size cancel:cancel
                      progress:DUZFSSubProgress(progress, 0.05, 0.85)];
    if (error == nil && replacing) {
        progress(0.92, NSLocalizedString(@"Replacing the volume...", nil));
        DUZFSPool *fresh = [self freshPoolNamed:targetPool.poolName
                                          error:&error];
        error = error ?: [self unmountVolume:old inPool:fresh];
        error = error ?: [self run:@"zfs" arguments:@[ @"destroy", @"-r", old ]
                           failure:NSLocalizedString(@"The old volume could "
                                                     @"not be removed.", nil)];
        // The copy is mounted already, so its folder goes away as well.
        fresh = error == nil ? [self freshPoolNamed:targetPool.poolName
                                              error:&error] : nil;
        error = error ?: [self renameVolume:target to:old inPool:fresh];
        for (NSString *setting in settings) {
            error = error ?: [self run:@"zfs"
                             arguments:@[ @"set", setting, old ]
                               failure:NSLocalizedString(@"The settings of the "
                                                         @"volume could not be "
                                                         @"restored.", nil)];
        }
        if (error == nil) {
            target = old;
        }
    }

    // The helper snapshots are nobody's business.
    NSError *cleanup = [self run:@"zfs" arguments:@[ @"destroy", snapshot ]
                         failure:NSLocalizedString(@"The temporary snapshot "
                                                   @"could not be removed.",
                                                   nil)];
    if (error == nil) {
        error = [self run:@"zfs" arguments:@[ @"destroy",
                     [NSString stringWithFormat:@"%@@%@", target, tag] ]
                  failure:NSLocalizedString(@"The temporary snapshot could not "
                                            @"be removed.", nil)];
    }
    return error ?: cleanup;
}

- (void)restoreAsked:(DUStorageObject *)source
              destination:(DUStorageObject *)destination
                  options:(NSDictionary *)options
                 progress:(DUZFSProgress)progress
               completion:(void (^)(NSError *error))completion
{
    [self spawn:^{
        BOOL fromZFS = [DUZFSPool poolOfObject:source] != nil;
        BOOL toZFS = [DUZFSPool poolOfObject:destination] != nil;
        if (!fromZFS && !toZFS) {
            NSError *refusal = [self refusalForObject:destination]
                ?: [self refusalForObject:source];
            if (refusal != nil) {
                completion(refusal);
                return;
            }
            [self.wrappedBackend restoreFromSource:source
                                       destination:destination
                                           options:options
                                          progress:progress
                                        completion:completion];
            return;
        }
        if (![source isKindOfClass:[DUZFSVolume class]] || !toZFS) {
            completion(DUErrorMake(DUErrorUnsupportedOperation,
                NSLocalizedString(@"Volumes of pools can only be copied to a "
                                  @"pool or to a volume of a pool.", nil)));
            return;
        }
        NSError *error = [self restoreVolume:(DUZFSVolume *)source
                                          to:destination
                                      cancel:options[@"duCancelCheck"]
                                    progress:progress];
        progress(1.0, error == nil
            ? NSLocalizedString(@"Restore completed successfully.", nil)
            : NSLocalizedString(@"Restore failed.", nil));
        completion(error);
    }];
}

#pragma mark - Check and repair

- (NSError *)checkPool:(NSString *)name repair:(BOOL)repair
                cancel:(DUZFSCancel)cancel progress:(DUZFSProgress)progress
{
    NSError *error = nil;
    DUZFSPool *pool = [self freshPoolNamed:name error:&error];
    if (pool == nil) {
        return error;
    }
    if (pool.scan.running && pool.scan.rebuilding) {
        return DUErrorMake(DUErrorDeviceBusy,
            NSLocalizedString(@"A disk of this pool is being rebuilt. Check it "
                              @"again when that is done.", nil));
    }
    if (repair) {
        if (pool.readOnly) {
            return DUErrorMake(DUErrorUnsupportedOperation,
                NSLocalizedString(@"This pool cannot be written to.", nil));
        }
        progress(0.0, NSLocalizedString(@"Forgetting old errors...", nil));
        error = [self run:@"zpool" arguments:@[ @"clear", name ]
                  failure:NSLocalizedString(@"The errors could not be cleared.",
                                            nil)];
        if (error != nil) {
            return error;
        }
    }

    if (pool.scan.running && !pool.scan.paused) {
        progress(pool.scan.fraction, NSLocalizedString(
            @"A check is already running; following it.", nil));
    } else {
        error = [self run:@"zpool" arguments:@[ @"scrub", name ]
                  failure:NSLocalizedString(@"The check could not be started.",
                                            nil)];
        // Somebody else may have started one meanwhile.
        if (error != nil && ![error.userInfo[kDUBackendDetailKey]
                containsString:@"currently scrubbing"]) {
            return error;
        }
        progress(0.0, NSLocalizedString(@"Checking all files...", nil));
    }

    for (;;) {
        pool = [self freshPoolNamed:name error:&error];
        if (pool == nil) {
            return error;
        }
        if (!pool.scan.running) {
            break;
        }
        if (DUZFSIsCancelled(cancel)) {
            NSError *stop = [self run:@"zpool"
                            arguments:@[ @"scrub", @"-s", name ]
                              failure:NSLocalizedString(@"The check could not "
                                                        @"be stopped.", nil)];
            return stop ?: DUZFSCancelledError();
        }
        NSString *message = pool.scan.timeLeft == nil
            ? NSLocalizedString(@"Checking all files...", nil)
            : [NSString stringWithFormat:
                NSLocalizedString(@"Checking all files, %@ left.", nil),
                pool.scan.timeLeft];
        progress(pool.scan.fraction, message);
        [NSThread sleepForTimeInterval:1.0];
    }

    if (pool.scan.canceled) {
        return DUErrorMake(DUErrorCancelled,
            NSLocalizedString(@"The check was stopped before it finished.",
                              nil));
    }
    progress(1.0, [NSString stringWithFormat:
        NSLocalizedString(@"Repaired: %@. Errors that remain: %llu.", nil),
        pool.scan.repaired ?: @"0B", pool.scan.errors]);
    for (DUZFSDisk *disk in pool.flattenedDisks) {
        if (!disk.isGroup && disk.readErrors + disk.writeErrors
                + disk.checksumErrors > 0) {
            progress(1.0, [NSString stringWithFormat:
                NSLocalizedString(@"Disk \"%@\": %llu read, %llu write and "
                                  @"%llu data errors.", nil),
                disk.displayName, disk.readErrors, disk.writeErrors,
                disk.checksumErrors]);
        }
    }
    for (NSString *file in pool.damagedFiles) {
        progress(1.0, [NSString stringWithFormat:
            NSLocalizedString(@"Damaged file: %@", nil), file]);
    }
    if (pool.scan.errors > 0 || pool.damagedFiles.count > 0 ||
        pool.health == DUZFSHealthFaulted) {
        return DUErrorMake(DUErrorVerificationFailed,
            NSLocalizedString(@"The pool has damaged data.", nil));
    }
    return nil;
}

// An ejected pool is opened for the check only and is ejected again after it,
// so it is found the way it was left.
- (NSError *)checkEjectedPool:(DUZFSPool *)pool repair:(BOOL)repair
                       cancel:(DUZFSCancel)cancel
                     progress:(DUZFSProgress)progress
{
    progress(0.0, [NSString stringWithFormat:
        NSLocalizedString(@"Opening the pool \"%@\"...", nil), pool.poolName]);
    NSError *error = [self importPool:pool mounting:NO mountPoint:NULL];
    if (error.userInfo[@"DUZFSNeedsForce"] != nil) {
        return DUErrorMake(DUErrorDeviceBusy, [NSString stringWithFormat:
            NSLocalizedString(@"The pool \"%@\" was last used by another "
                              @"computer. Mount it first, then check it.",
                              nil), pool.poolName]);
    }
    if (error != nil) {
        return error;
    }
    error = [self checkPool:pool.poolName repair:repair cancel:cancel
                   progress:progress];
    NSError *ejecting = [self exportPool:pool.poolName];
    if (ejecting == nil) {
        progress(1.0, NSLocalizedString(@"The pool was ejected again.", nil));
    }
    return error ?: ejecting;
}

- (NSError *)checkOne:(DUStorageObject *)object repair:(BOOL)repair
               cancel:(DUZFSCancel)cancel progress:(DUZFSProgress)progress
{
    DUZFSPool *pool = [DUZFSPool poolBehindObject:object];
    NSError *error = nil;
    if (pool == nil && DUZFSIsZFSPartition(object) &&
        [self.unidentifiedIdentifiers containsObject:object.identifier]) {
        pool = [self ejectedPoolOnNode:object.backendPath error:&error];
        if (pool == nil) {
            return error;
        }
    }
    if (pool != nil) {
        return pool.imported
            ? [self checkPool:pool.poolName repair:repair cancel:cancel
                     progress:progress]
            : [self checkEjectedPool:pool repair:repair cancel:cancel
                            progress:progress];
    }
    error = [self refusalForObject:object];
    if (error != nil) {
        return error;
    }
    return [self await:^(void (^done)(NSError *)) {
        if (repair) {
            [self.wrappedBackend repairObject:object progress:progress
                                   completion:done];
        } else {
            [self.wrappedBackend verifyObject:object progress:progress
                                   completion:done];
        }
    }];
}

// Everything users mount is below /media; the rest was mounted by the system
// at startup and has to stay.
static BOOL DUZFSInUseBySystem(DUStorageObject *part)
{
    for (DUStorageObject *row in [part flattenObjects]) {
        if (![row isKindOfClass:[DUStorageVolume class]]) {
            continue;
        }
        DUStorageVolume *volume = (DUStorageVolume *)row;
        if (volume.mounted && ![volume.mountPoint hasPrefix:@"/media/"]) {
            return YES;
        }
    }
    return NO;
}

- (NSError *)checkPartsOfDisk:(DUStorageObject *)disk repair:(BOOL)repair
                       cancel:(DUZFSCancel)cancel
                     progress:(DUZFSProgress)progress
{
    NSMutableArray<DUStorageObject *> *parts = [NSMutableArray array];
    for (DUStorageObject *part in disk.children) {
        if (repair && DUZFSInUseBySystem(part)) {
            progress(0.0, [NSString stringWithFormat:NSLocalizedString(
                @"Skipping \"%@\": the running system uses it.", nil),
                part.displayName]);
        } else if (repair ? part.capabilities.canRepair
                          : part.capabilities.canVerify) {
            [parts addObject:part];
        } else {
            progress(0.0, [NSString stringWithFormat:NSLocalizedString(
                @"Skipping \"%@\": it cannot be checked.", nil),
                part.displayName]);
        }
    }
    if (parts.count == 0) {
        return DUErrorMake(DUErrorUnsupportedOperation,
            NSLocalizedString(@"Nothing on this disk can be checked.", nil));
    }
    NSError *first = nil;
    for (NSUInteger i = 0; i < parts.count; i++) {
        if (DUZFSIsCancelled(cancel)) {
            return DUZFSCancelledError();
        }
        DUStorageObject *part = parts[i];
        double start = (double)i / parts.count;
        progress(start, part.displayName);
        // Repairing needs it unmounted; afterwards it is as it was.
        BOOL wasMounted = part.pool == nil && part.capabilities.canUnmount;
        NSError *error = [self checkOne:part repair:repair cancel:cancel
                               progress:DUZFSSubProgress(
                                   progress, start,
                                   1.0 / parts.count)];
        if (repair && wasMounted) {
            NSError *mounting = [self await:^(void (^done)(NSError *)) {
                [self.wrappedBackend mountObject:part
                    completion:^(NSError *failure, NSString *folder) {
                    (void)folder;
                    done(failure);
                }];
            }];
            error = error ?: mounting;
        }
        if (error.code == DUErrorCancelled) {
            return error;
        }
        if (error != nil) {
            progress(start, error.localizedDescription);
        }
        first = first ?: error;
    }
    return first;
}

- (void)checkObject:(DUStorageObject *)object repair:(BOOL)repair
           progress:(DUZFSProgress)progress
         completion:(void (^)(NSError *error))completion
{
    DUZFSCancel cancel = self.checkCancel;
    // The platform's own check of a disk knows nothing of pools, and has no
    // repair of a whole disk at all.
    BOOL partWise = object.pool == nil && object.children.count > 0 &&
        [object isKindOfClass:[DUStorageDevice class]] &&
        (repair || [self hasPoolPartition:object]);
    [self spawn:^{
        completion(partWise
            ? [self checkPartsOfDisk:object repair:repair cancel:cancel
                            progress:progress]
            : [self checkOne:object repair:repair cancel:cancel
                    progress:progress]);
    }];
}

@end
