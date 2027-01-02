/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

// The commands of DUZFSAction.

#import "DUZFSStorageBackendPrivate.h"

#import "DUParsing.h"
#import "DUStorageCapabilities.h"

static NSError *DUZFSInvalid(NSString *text)
{
    return DUErrorMake(DUErrorInvalidArgument, text);
}

static NSError *DUZFSRefused(NSString *text)
{
    return DUErrorMake(DUErrorUnsupportedOperation, text);
}

static NSString *DUZFSBytes(unsigned long long bytes)
{
    return bytes == 0 ? @"none"
        : [NSString stringWithFormat:@"%llu", bytes];
}

// The disks of the pool that hold data, as zpool lists them.
static NSArray<DUZFSDisk *> *DUZFSDataSets(DUZFSPool *pool)
{
    NSMutableArray<DUZFSDisk *> *sets = [NSMutableArray array];
    for (DUZFSDisk *disk in pool.disks) {
        if (![@[ @"logs", @"cache", @"spares", @"special", @"dedup" ]
                containsObject:disk.kind]) {
            [sets addObject:disk];
        }
    }
    return sets;
}

// The disk of a fresh pool that the one the user chose stands for.
static DUZFSDisk *DUZFSSameDisk(DUZFSPool *pool, DUZFSDisk *disk)
{
    for (DUZFSDisk *candidate in pool.flattenedDisks) {
        if ([candidate.token isEqualToString:disk.token]) {
            return candidate;
        }
    }
    return nil;
}

@implementation DUZFSStorageBackend (Actions)

// A volume of a fresh read of its pool, with the pool.
- (DUZFSVolume *)freshVolume:(DUStorageObject *)object
                        pool:(DUZFSPool **)poolOut
                       error:(NSError **)error
{
    DUZFSPool *old = [DUZFSPool poolOfObject:object];
    DUZFSPool *pool = [self freshPoolNamed:old.poolName error:error];
    DUZFSVolume *volume =
        (DUZFSVolume *)[pool objectForIdentifier:object.identifier];
    if (pool != nil && volume == nil && error != NULL) {
        *error = DUErrorMake(DUErrorDeviceNotFound,
            NSLocalizedString(@"The volume is no longer there.", nil));
    }
    if (poolOut != NULL) {
        *poolOut = pool;
    }
    return volume;
}

// Prepares the chosen disks, stopping at the first that cannot be.
- (NSArray<NSString *> *)prepare:(NSArray<DUStorageObject *> *)devices
                            name:(NSString *)name cancel:(DUZFSCancel)cancel
                        progress:(DUZFSProgress)progress
                           error:(NSError **)error
{
    // All are checked before the first is written.
    for (DUStorageObject *device in devices) {
        NSError *refusal = [self refusalForObject:device];
        if (refusal != nil) {
            *error = refusal;
            return nil;
        }
    }
    NSMutableArray<NSString *> *nodes = [NSMutableArray array];
    for (NSUInteger i = 0; i < devices.count; i++) {
        NSString *node = [self prepareObject:devices[i] name:name cancel:cancel
            progress:DUZFSSubProgress(progress, (double)i / devices.count,
                                      1.0 / devices.count)
               error:error];
        if (node == nil) {
            return nil;
        }
        [nodes addObject:node];
    }
    return nodes;
}

- (NSError *)createPool:(DUZFSAction *)action progress:(DUZFSProgress)progress
{
    NSString *problem = [DUZFSAction problemWithName:action.name ?: @""
                                             forPool:YES];
    if (problem == nil && action.password != nil) {
        problem = [DUZFSAction problemWithPassword:action.password];
    }
    if (problem != nil) {
        return DUZFSInvalid(problem);
    }
    if (action.devices.count <
            [DUZFSAction minimumDisksForLayout:action.layout]) {
        return DUZFSInvalid(NSLocalizedString(@"This arrangement needs more "
                                              @"disks.", nil));
    }
    NSError *error = nil;
    NSArray<NSString *> *nodes =
        [self prepare:action.devices name:action.name cancel:action.cancelCheck
             progress:DUZFSSubProgress(progress, 0.0, 0.8) error:&error];
    if (nodes == nil) {
        return error;
    }
    progress(0.85, NSLocalizedString(@"Creating the pool...", nil));
    [self createPoolNamed:action.name layout:action.layout nodes:nodes
                 password:action.password error:&error];
    return error;
}

- (NSError *)deletePool:(DUZFSPool *)chosen
{
    NSError *error = nil;
    DUZFSPool *pool = [self freshPoolNamed:chosen.poolName error:&error];
    if (pool == nil) {
        return error;
    }
    if (pool.holdsRunningSystem) {
        return DUZFSRefused(NSLocalizedString(@"The running system is on this "
                                              @"pool.", nil));
    }
    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    for (DUStorageObject *object in [pool flattenObjects]) {
        if ([object isKindOfClass:[DUZFSVolume class]]) {
            DUZFSVolume *volume = (DUZFSVolume *)object;
            if (volume.systemVolume) {
                return DUZFSRefused(NSLocalizedString(
                    @"The running system needs a volume of this pool.", nil));
            }
            if (volume.mounted) {
                [folders addObject:volume.mountPoint];
            }
        }
    }
    NSArray<NSString *> *nodes = pool.devicePaths;
    // Unmounting first announces each volume to the desktop.
    for (DUStorageObject *object in [pool.children copy]) {
        error = error ?: [self unmountVolume:
            ((DUZFSVolume *)object).datasetName inPool:pool];
    }
    error = error ?: [self run:@"zpool"
                     arguments:@[ @"destroy", pool.poolName ]
                       failure:NSLocalizedString(@"The pool could not be "
                                                 @"deleted.", nil)];
    if (error != nil) {
        return error;
    }
    [self removeEmptyFolders:folders];
    for (NSString *node in nodes) {
        // A disk that is gone has nothing to clear.
        if (![[NSFileManager defaultManager] fileExistsAtPath:node]) {
            continue;
        }
        // The partitions are blank afterwards, not a deleted pool's.
        error = error ?: [self run:@"zpool"
                         arguments:@[ @"labelclear", @"-f", node ]
                           failure:NSLocalizedString(@"A disk of the deleted "
                                                     @"pool could not be "
                                                     @"cleared.", nil)];
    }
    return error;
}

// zfs create options for the given settings.
static void DUZFSAddSettings(NSMutableArray<NSString *> *arguments,
                             unsigned long long quota,
                             unsigned long long reserve)
{
    if (quota > 0) {
        [arguments addObjectsFromArray:@[ @"-o", [@"quota="
            stringByAppendingString:DUZFSBytes(quota)] ]];
    }
    if (reserve > 0) {
        [arguments addObjectsFromArray:@[ @"-o", [@"reservation="
            stringByAppendingString:DUZFSBytes(reserve)] ]];
    }
}

- (NSError *)addVolume:(DUZFSAction *)action
{
    NSString *problem = [DUZFSAction problemWithName:action.name ?: @""
                                             forPool:NO];
    if (problem == nil && action.password != nil) {
        problem = [DUZFSAction problemWithPassword:action.password];
    }
    if (problem != nil) {
        return DUZFSInvalid(problem);
    }
    NSError *error = nil;
    DUZFSPool *pool = nil;
    NSString *parent = nil;
    if ([action.target isKindOfClass:[DUZFSPool class]]) {
        pool = [self freshPoolNamed:((DUZFSPool *)action.target).poolName
                              error:&error];
        parent = pool.poolName;
    } else {
        parent = [self freshVolume:action.target pool:&pool
                             error:&error].datasetName;
    }
    if (parent == nil) {
        return error;
    }
    if (pool.readOnly) {
        return DUZFSRefused(NSLocalizedString(@"This pool cannot be written "
                                              @"to.", nil));
    }
    NSString *name = [parent stringByAppendingPathComponent:action.name];
    if ([self datasetExists:name]) {
        return DUZFSInvalid(NSLocalizedString(@"There already is a volume of "
                                              @"this name.", nil));
    }
    NSError *occupied = [self folderProblemForDataset:name];
    if (occupied != nil) {
        return occupied;
    }
    NSMutableArray<NSString *> *arguments =
        [NSMutableArray arrayWithObject:@"create"];
    if (action.password != nil) {
        [arguments addObjectsFromArray:@[ @"-o", @"encryption=on", @"-o",
            @"keyformat=passphrase", @"-o", @"keylocation=prompt" ]];
    }
    DUZFSAddSettings(arguments, action.quotaBytes, action.reserveBytes);
    [arguments addObjectsFromArray:@[ @"-o", action.compressed
        ? @"compression=on" : @"compression=off", name ]];
    error = [self run:@"zfs" arguments:arguments
                input:[action.password stringByAppendingString:@"\n"]
              failure:NSLocalizedString(@"The volume could not be made.", nil)];
    return error ?: [self giveToUser:name];
}

- (NSError *)deleteVolume:(DUZFSVolume *)chosen
{
    NSError *error = nil;
    DUZFSPool *pool = nil;
    DUZFSVolume *volume = [self freshVolume:chosen pool:&pool error:&error];
    if (volume == nil) {
        return error;
    }
    // Nested volumes go along, so the same rules hold for them.
    if (!volume.capabilities.canErase && !volume.virtualDisk) {
        return DUZFSRefused(NSLocalizedString(@"This volume cannot be deleted.",
                                              nil));
    }
    NSString *dataset = volume.datasetName;
    NSString *refusal = [self cloneProblemBelow:dataset error:&error];
    if (refusal != nil) {
        return DUErrorMake(DUErrorDeviceBusy, refusal);
    }
    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    for (DUStorageObject *object in [volume flattenObjects]) {
        if (((DUZFSVolume *)object).mounted) {
            [folders addObject:((DUZFSVolume *)object).mountPoint];
        }
    }
    error = error ?: [self unmountVolume:dataset inPool:pool];
    error = error ?: [self run:@"zfs"
                     arguments:@[ @"destroy", @"-r", dataset ]
                       failure:NSLocalizedString(@"The volume could not be "
                                                 @"deleted.", nil)];
    if (error == nil) {
        [self removeEmptyFolders:folders];
    }
    return error;
}

- (NSError *)changeVolume:(DUZFSAction *)action
{
    NSError *error = nil;
    DUZFSPool *pool = nil;
    DUZFSVolume *volume = [self freshVolume:action.target pool:&pool
                                      error:&error];
    if (volume == nil) {
        return error;
    }
    NSString *dataset = volume.datasetName;
    NSString *renamed = nil;
    if (action.name.length > 0 &&
        ![action.name isEqualToString:dataset.lastPathComponent]) {
        NSString *problem = [DUZFSAction problemWithName:action.name
                                                 forPool:NO];
        if (problem != nil) {
            return DUZFSInvalid(problem);
        }
        if (volume.systemVolume ||
            [dataset rangeOfString:@"/"].location == NSNotFound) {
            return DUZFSRefused(NSLocalizedString(
                @"This volume cannot be renamed.", nil));
        }
        renamed = [[dataset stringByDeletingLastPathComponent]
            stringByAppendingPathComponent:action.name];
        NSError *occupied = [self folderProblemForDataset:renamed];
        if (occupied != nil) {
            return occupied;
        }
    }
    NSMutableArray<NSString *> *settings = [NSMutableArray array];
    if (action.quotaBytes != volume.quotaBytes) {
        [settings addObject:[@"quota=" stringByAppendingString:
                                DUZFSBytes(action.quotaBytes)]];
    }
    if (action.reserveBytes != volume.reserveBytes) {
        [settings addObject:[@"reservation=" stringByAppendingString:
                                DUZFSBytes(action.reserveBytes)]];
    }
    // Only when changed, so that an inherited setting stays inherited.
    if (action.compressed != volume.compressed) {
        [settings addObject:action.compressed ? @"compression=on"
                                              : @"compression=off"];
    }
    for (NSString *setting in settings) {
        error = error ?: [self run:@"zfs"
                         arguments:@[ @"set", setting, dataset ]
                           failure:NSLocalizedString(@"The setting could not "
                                                     @"be changed.", nil)];
    }
    if (error == nil && renamed != nil) {
        error = [self renameVolume:dataset to:renamed inPool:pool];
    }
    return error;
}

- (NSError *)unlockVolume:(DUZFSAction *)action
{
    NSError *error = nil;
    DUZFSPool *pool = nil;
    DUZFSVolume *volume = [self freshVolume:action.target pool:&pool
                                      error:&error];
    if (volume == nil) {
        return error;
    }
    NSString *root = volume.encryptionRoot ?: volume.datasetName;
    if (volume.locked) {
        error = [self run:@"zfs" arguments:@[ @"load-key", root ]
                    input:[action.password stringByAppendingString:@"\n"]
                  failure:NSLocalizedString(@"The volume could not be "
                                            @"unlocked.", nil)];
        if (error != nil) {
            NSString *detail = error.userInfo[kDUBackendDetailKey];
            if ([detail containsString:@"Incorrect key"]) {
                return DUErrorMake(DUErrorPermissionDenied,
                    NSLocalizedString(@"The password is not correct.", nil));
            }
            return error;
        }
    }
    pool = [self freshPoolNamed:pool.poolName error:&error];
    if (pool == nil) {
        return error;
    }
    for (DUStorageObject *object in [pool flattenObjects]) {
        if (![object isKindOfClass:[DUZFSVolume class]]) {
            continue;
        }
        DUZFSVolume *each = (DUZFSVolume *)object;
        if ([each.encryptionRoot isEqualToString:root] &&
            each.capabilities.canMount) {
            error = error ?: [self mountDataset:each.datasetName
                                     mountPoint:NULL];
        }
    }
    return error;
}

- (NSError *)lockVolume:(DUZFSVolume *)chosen
{
    NSError *error = nil;
    DUZFSPool *pool = nil;
    DUZFSVolume *volume = [self freshVolume:chosen pool:&pool error:&error];
    if (volume == nil) {
        return error;
    }
    if (!volume.encrypted) {
        return DUZFSRefused(NSLocalizedString(@"This volume is not encrypted.",
                                              nil));
    }
    NSString *root = volume.encryptionRoot ?: volume.datasetName;
    for (DUStorageObject *object in [pool flattenObjects]) {
        if ([object isKindOfClass:[DUZFSVolume class]] &&
            [((DUZFSVolume *)object).encryptionRoot isEqualToString:root]) {
            error = error ?: [self unmountVolume:
                ((DUZFSVolume *)object).datasetName inPool:pool];
            // The flags of the pool read before are out of date now.
            pool = [self freshPoolNamed:pool.poolName error:&error] ?: pool;
        }
    }
    return error ?: [self run:@"zfs" arguments:@[ @"unload-key", root ]
                      failure:NSLocalizedString(@"The volume could not be "
                                                @"locked.", nil)];
}

- (NSError *)changePassword:(DUZFSAction *)action
{
    NSString *problem =
        [DUZFSAction problemWithPassword:action.password ?: @""];
    if (problem != nil) {
        return DUZFSInvalid(problem);
    }
    NSError *error = nil;
    DUZFSVolume *volume = [self freshVolume:action.target pool:NULL
                                      error:&error];
    if (volume == nil) {
        return error;
    }
    if (!volume.encrypted || volume.locked) {
        return DUZFSRefused(NSLocalizedString(@"Unlock the volume first.",
                                              nil));
    }
    return [self run:@"zfs"
           arguments:@[ @"change-key", @"-o", @"keylocation=prompt", @"-o",
                        @"keyformat=passphrase",
                        volume.encryptionRoot ?: volume.datasetName ]
               input:[action.password stringByAppendingString:@"\n"]
             failure:NSLocalizedString(@"The password could not be changed.",
                                       nil)];
}

- (NSError *)takeSnapshot:(DUZFSAction *)action
{
    NSString *problem = [DUZFSAction problemWithName:action.name ?: @""
                                             forPool:NO];
    if (problem != nil) {
        return DUZFSInvalid(problem);
    }
    DUZFSVolume *volume = (DUZFSVolume *)action.target;
    return [self run:@"zfs"
           arguments:@[ @"snapshot", [NSString stringWithFormat:@"%@@%@",
                            volume.datasetName, action.name] ]
             failure:NSLocalizedString(@"The snapshot could not be taken.",
                                       nil)];
}

- (NSError *)deleteSnapshots:(DUZFSAction *)action
{
    NSError *error = nil;
    for (DUZFSSnapshot *snapshot in action.snapshots) {
        error = error ?: [self run:@"zfs"
            arguments:@[ @"destroy", snapshot.fullName ]
              failure:[NSString stringWithFormat:
                  NSLocalizedString(@"The snapshot \"%@\" could not be "
                                    @"deleted.", nil), snapshot.name]];
    }
    return error;
}

- (NSError *)restoreSnapshot:(DUZFSAction *)action
{
    NSError *error = nil;
    DUZFSPool *pool = nil;
    DUZFSVolume *volume = [self freshVolume:action.target pool:&pool
                                      error:&error];
    if (volume == nil) {
        return error;
    }
    if (volume.systemVolume || pool.readOnly) {
        return DUZFSRefused(NSLocalizedString(
            @"This volume cannot be restored while it is in use by the "
            @"system.", nil));
    }
    DUZFSSnapshot *target = action.snapshots.firstObject;
    NSArray<DUZFSSnapshot *> *all = [self snapshotsOfVolume:volume
                                                      error:&error];
    if (all == nil) {
        return error;
    }
    BOOL newer = NO;
    for (DUZFSSnapshot *snapshot in all) {
        if (newer && snapshot.clones.count > 0) {
            return DUErrorMake(DUErrorDeviceBusy, [NSString stringWithFormat:
                NSLocalizedString(@"Volumes were made from snapshots newer "
                                  @"than this one: %@. Delete them first.",
                                  nil),
                [snapshot.clones componentsJoinedByString:@", "]]);
        }
        newer = newer || [snapshot.fullName isEqualToString:target.fullName];
    }
    if (!newer) {
        return DUErrorMake(DUErrorDeviceNotFound,
            NSLocalizedString(@"The snapshot is no longer there.", nil));
    }
    return [self run:@"zfs"
           arguments:@[ @"rollback", @"-r", target.fullName ]
             failure:NSLocalizedString(@"The volume could not be restored.",
                                       nil)];
}

- (NSError *)copySnapshot:(DUZFSAction *)action
{
    NSString *problem = [DUZFSAction problemWithName:action.name ?: @""
                                             forPool:NO];
    if (problem != nil) {
        return DUZFSInvalid(problem);
    }
    DUZFSVolume *volume = (DUZFSVolume *)action.target;
    NSString *dataset = volume.datasetName;
    NSString *parent = [dataset rangeOfString:@"/"].location == NSNotFound
        ? dataset : [dataset stringByDeletingLastPathComponent];
    NSString *name = [parent stringByAppendingPathComponent:action.name];
    if ([self datasetExists:name]) {
        return DUZFSInvalid(NSLocalizedString(@"There already is a volume of "
                                              @"this name.", nil));
    }
    NSError *occupied = [self folderProblemForDataset:name];
    if (occupied != nil) {
        return occupied;
    }
    NSError *error = [self run:@"zfs"
        arguments:@[ @"clone", action.snapshots.firstObject.fullName, name ]
          failure:NSLocalizedString(@"The volume could not be made.", nil)];
    return error ?: [self giveToUser:name];
}

// Waits for the rebuild that a replaced or added disk starts. Cancel only
// stops waiting.
- (NSError *)awaitRebuild:(NSString *)poolName cancel:(DUZFSCancel)cancel
                 progress:(DUZFSProgress)progress
{
    for (;;) {
        NSError *error = nil;
        DUZFSPool *pool = [self freshPoolNamed:poolName error:&error];
        if (pool == nil) {
            return error;
        }
        if (!(pool.scan.running && pool.scan.rebuilding)) {
            return nil;
        }
        if (DUZFSIsCancelled(cancel)) {
            return DUZFSCancelledError();
        }
        progress(pool.scan.fraction,
                 NSLocalizedString(@"Rebuilding the disk...", nil));
        [NSThread sleepForTimeInterval:1.0];
    }
}

- (NSError *)changeDisks:(DUZFSAction *)action progress:(DUZFSProgress)progress
{
    NSError *error = nil;
    DUZFSPool *pool = [self freshPoolNamed:
        ((DUZFSPool *)action.target).poolName error:&error];
    if (pool == nil) {
        return error;
    }
    if (pool.readOnly) {
        return DUZFSRefused(NSLocalizedString(@"This pool cannot be written "
                                              @"to.", nil));
    }
    DUZFSDisk *disk = nil;
    if (action.disk != nil) {
        disk = DUZFSSameDisk(pool, action.disk);
        if (disk == nil) {
            return DUErrorMake(DUErrorDeviceNotFound,
                NSLocalizedString(@"The disk is no longer in this pool.", nil));
        }
    }

    NSString *group = nil;
    if (action.kind == DUZFSActionAddSpace) {
        NSArray<DUZFSDisk *> *sets = DUZFSDataSets(pool);
        DUZFSDisk *first = sets.firstObject;
        group = [first isGroup] ? first.kind : nil;
        NSUInteger needed = [first isGroup] ? first.children.count : 1;
        if ([group isEqualToString:@"draid"]) {
            return DUZFSRefused(NSLocalizedString(
                @"Disks cannot be added to this pool here.", nil));
        }
        // Another set of another kind would leave part of the data less safe.
        if (group != nil && action.devices.count != needed) {
            return DUZFSInvalid([NSString stringWithFormat:
                NSLocalizedString(@"Choose %lu disks, as many as the existing "
                                  @"set has.", nil), (unsigned long)needed]);
        }
    }

    NSArray<NSString *> *nodes = nil;
    if (action.devices.count > 0) {
        nodes = [self prepare:action.devices name:pool.poolName
                       cancel:action.cancelCheck
                     progress:DUZFSSubProgress(progress, 0.0, 0.3)
                        error:&error];
        if (nodes == nil) {
            return error;
        }
    }
    NSString *name = pool.poolName;
    DUZFSProgress rest = DUZFSSubProgress(progress, 0.3, 0.7);
    switch (action.kind) {
    case DUZFSActionAddSpace: {
        NSMutableArray<NSString *> *arguments =
            [NSMutableArray arrayWithObjects:@"add", name, nil];
        if (group != nil) {
            [arguments addObject:group];
        }
        [arguments addObjectsFromArray:nodes];
        return [self run:@"zpool" arguments:arguments
                 failure:NSLocalizedString(@"The disks could not be added.",
                                           nil)];
    }
    case DUZFSActionAddSpare:
        return [self run:@"zpool"
               arguments:@[ @"add", name, @"spare", nodes.firstObject ]
                 failure:NSLocalizedString(@"The spare disk could not be "
                                           @"added.", nil)];
    case DUZFSActionMirrorDisk:
        error = [self run:@"zpool"
                arguments:@[ @"attach", name, disk.token, nodes.firstObject ]
                  failure:NSLocalizedString(@"The disk could not be mirrored.",
                                            nil)];
        return error ?: [self awaitRebuild:name cancel:action.cancelCheck
                                  progress:rest];
    case DUZFSActionReplaceDisk:
        error = [self run:@"zpool"
                arguments:@[ @"replace", @"-f", name, disk.token,
                             nodes.firstObject ]
                  failure:NSLocalizedString(@"The disk could not be replaced.",
                                            nil)];
        return error ?: [self awaitRebuild:name cancel:action.cancelCheck
                                  progress:rest];
    case DUZFSActionRemoveDisk:
        return [self removeDisk:disk fromPool:pool cancel:action.cancelCheck
                       progress:progress];
    case DUZFSActionTurnDiskOff:
        return [self run:@"zpool" arguments:@[ @"offline", name, disk.token ]
                 failure:NSLocalizedString(@"The disk could not be turned off.",
                                           nil)];
    case DUZFSActionTurnDiskOn:
        error = [self run:@"zpool" arguments:@[ @"online", name, disk.token ]
                  failure:NSLocalizedString(@"The disk could not be turned on.",
                                            nil)];
        return error ?: [self awaitRebuild:name cancel:action.cancelCheck
                                  progress:rest];
    default:
        return DUZFSRefused(NSLocalizedString(@"This cannot be done here.",
                                              nil));
    }
}

- (NSError *)removeDisk:(DUZFSDisk *)disk fromPool:(DUZFSPool *)pool
                 cancel:(DUZFSCancel)cancel progress:(DUZFSProgress)progress
{
    NSString *failure = NSLocalizedString(@"The disk could not be removed.",
                                          nil);
    DUZFSDisk *group = disk.parent;
    if (group != nil && ([group.kind hasPrefix:@"raidz"] ||
                         [group.kind isEqualToString:@"draid"])) {
        return DUZFSRefused(NSLocalizedString(
            @"A disk cannot be taken out of a parity set. Replace it instead.",
            nil));
    }
    if (group != nil && [group.kind isEqualToString:@"mirror"]) {
        return [self run:@"zpool"
               arguments:@[ @"detach", pool.poolName, disk.token ]
                 failure:failure];
    }
    NSError *error = [self run:@"zpool"
                     arguments:@[ @"remove", pool.poolName, disk.token ]
                       failure:failure];
    // The data of a disk taken out is moved to the others first.
    while (error == nil) {
        DUProcessResult *status =
            [self read:@"zpool" arguments:@[ @"status", pool.poolName ]
                 error:&error];
        if (status == nil) {
            return error;
        }
        NSRange evacuation = [status.standardOutput
            rangeOfString:@"Evacuation of "];
        if (evacuation.location == NSNotFound) {
            break;
        }
        NSString *text = [status.standardOutput
            substringFromIndex:evacuation.location];
        if ([text rangeOfString:@"in progress"].location == NSNotFound) {
            break;
        }
        NSRange done = [text rangeOfString:@"% done"];
        double percent = 0;
        if (done.location != NSNotFound) {
            percent = [[[text substringToIndex:done.location]
                componentsSeparatedByString:@" "].lastObject doubleValue];
        }
        if (DUZFSIsCancelled(cancel)) {
            error = [self run:@"zpool"
                    arguments:@[ @"remove", @"-s", pool.poolName ]
                      failure:failure];
            return error ?: DUZFSCancelledError();
        }
        progress(percent / 100.0,
                 NSLocalizedString(@"Moving files to the other disks...", nil));
        [NSThread sleepForTimeInterval:1.0];
    }
    return error;
}

- (NSError *)carryOut:(DUZFSAction *)action progress:(DUZFSProgress)progress
{
    switch (action.kind) {
    case DUZFSActionCreatePool:
        return [self createPool:action progress:progress];
    case DUZFSActionDeletePool:
        return [self deletePool:(DUZFSPool *)action.target];
    case DUZFSActionAddVolume:
        return [self addVolume:action];
    case DUZFSActionDeleteVolume:
        return [self deleteVolume:(DUZFSVolume *)action.target];
    case DUZFSActionChangeVolume:
        return [self changeVolume:action];
    case DUZFSActionUnlockVolume:
        return [self unlockVolume:action];
    case DUZFSActionLockVolume:
        return [self lockVolume:(DUZFSVolume *)action.target];
    case DUZFSActionChangePassword:
        return [self changePassword:action];
    case DUZFSActionTakeSnapshot:
        return [self takeSnapshot:action];
    case DUZFSActionDeleteSnapshots:
        return [self deleteSnapshots:action];
    case DUZFSActionRestoreSnapshot:
        return [self restoreSnapshot:action];
    case DUZFSActionCopySnapshot:
        return [self copySnapshot:action];
    case DUZFSActionAddSpace:
    case DUZFSActionAddSpare:
    case DUZFSActionMirrorDisk:
    case DUZFSActionReplaceDisk:
    case DUZFSActionRemoveDisk:
    case DUZFSActionTurnDiskOff:
    case DUZFSActionTurnDiskOn:
        return [self changeDisks:action progress:progress];
    }
    return DUZFSRefused(NSLocalizedString(@"This cannot be done here.", nil));
}

- (void)performAsked:(DUZFSAction *)action
             progress:(void (^)(double progress, NSString *message))progress
           completion:(void (^)(NSError *error))completion
{
    [self spawn:^{
        DUZFSProgress report = DUZFSSubProgress(progress, 0.0, 1.0);
        NSError *error = [self missingToolsError]
            ?: (DUZFSIsCancelled(action.cancelCheck)
                    ? DUZFSCancelledError() : nil)
            ?: [self carryOut:action progress:report];
        if (error == nil) {
            report(1.0, [action title]);
        }
        completion(error);
    }];
}

@end
