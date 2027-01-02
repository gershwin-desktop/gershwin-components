/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUStorageManager.h"

#import "DUErrors.h"
#import "DUOpticalMedia.h"
#import "DURAIDSet.h"
#import "DUZFSOperation.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"
#import "DUNotifications.h"
#import "DUCreateImageOperation.h"
#import "DUConvertImageOperation.h"
#import "DUResizeImageOperation.h"
#import "DUBurnOperation.h"
#import "DUBlankDiscOperation.h"
#import "DUVerifyDiscOperation.h"
#import "DUOperation.h"
#import "DUOperationManager.h"
#import "DUStorageBackend.h"
#import "DUDiskImage.h"
#import "DUPartition.h"
#import "DUStorageDevice.h"
#import "DUStorageVolume.h"
#import "DURepairOperation.h"
#import "DUVerifyOperation.h"

// Per-operation UI callbacks registered by the convenience starters.
@interface DUCallbackPair : NSObject
@property (nonatomic, copy) void (^progress)(double progress, NSString *message);
@property (nonatomic, copy) void (^completion)(NSError *error);
@end
@implementation DUCallbackPair
@end

@implementation DUStorageManager {
    NSLock *_lock;
    id<DUStorageBackend> _backend;
    DUOperationManager *_operationManager;
    NSArray<DUStorageObject *> *_currentObjects;
    NSMutableSet<NSString *> *_busyIdentifiers;

    // operation identifier -> locked resource identifier, so finished
    // operations release exactly the lock they acquired.
    NSMutableDictionary<NSString *, NSString *> *_operationLocks;
    // operation identifier -> UI callbacks for started convenience ops.
    NSMutableDictionary<NSString *, DUCallbackPair *> *_operationCallbacks;
}

- (instancetype)initWithBackend:(id<DUStorageBackend>)backend
                operationManager:(DUOperationManager *)operationManager
{
    NSParameterAssert(backend != nil);
    NSParameterAssert(operationManager != nil);
    if ((self = [super init]) == nil) {
        return nil;
    }
    _lock = [[NSLock alloc] init];
    _backend = backend;
    _operationManager = operationManager;
    _currentObjects = @[];
    _busyIdentifiers = [NSMutableSet set];
    _operationLocks = [NSMutableDictionary dictionary];
    _operationCallbacks = [NSMutableDictionary dictionary];

    // One permanent observer handles lock release and callback forwarding
    // for every operation; no per-op observer churn.
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationNotification:)
               name:DUOperationDidStartNotification
             object:nil];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationNotification:)
               name:DUOperationDidUpdateNotification
             object:nil];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationNotification:)
               name:DUOperationDidFinishNotification
             object:nil];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationNotification:)
               name:DUOperationDidFailNotification
             object:nil];

    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (id<DUStorageBackend>)backend
{
    return _backend;
}

- (DUOperationManager *)operationManager
{
    return _operationManager;
}

// --- Snapshot ------------------------------------------------------------

- (NSArray<DUStorageObject *> *)currentObjects
{
    [_lock lock];
    NSArray *snapshot = [_currentObjects copy];
    [_lock unlock];
    return snapshot;
}

- (DUStorageObject *)objectForIdentifier:(NSString *)identifier
{
    if (identifier.length == 0) {
        return nil;
    }
    for (DUStorageObject *root in self.currentObjects) {
        DUStorageObject *hit = [root objectForIdentifier:identifier];
        if (hit != nil) {
            return hit;
        }
    }
    return nil;
}

- (BOOL)objectNeedsWake:(DUStorageObject *)object
{
    DUStorageObject *root = object;
    while (root.parent != nil) {
        root = root.parent;
    }
    return [root isKindOfClass:[DUStorageDevice class]] &&
        (((DUStorageDevice *)root).mediumEjected ||
         ((DUStorageDevice *)root).mediumUnchecked);
}

- (DUStorageObject *)wakeObject:(DUStorageObject *)object
                          error:(NSError **)error
{
    if (![self objectNeedsWake:object]) {
        return object;
    }
    NSError *wakeError = nil;
    if (![_backend respondsToSelector:@selector(startMediumOfObject:error:)]) {
        wakeError = DUErrorMake(DUErrorUnsupportedOperation,
                                NSLocalizedString(@"This disk was ejected. "
                                                  @"Unplug it and plug it in "
                                                  @"again.", nil));
    } else if ([_backend startMediumOfObject:object error:&wakeError] &&
               [self refreshWithError:&wakeError]) {
        DUStorageObject *fresh = [self objectForIdentifier:object.identifier];
        if (fresh != nil && ![self objectNeedsWake:fresh]) {
            return fresh;
        }
        wakeError = DUErrorMake(DUErrorDeviceNotFound,
                                NSLocalizedString(@"The disk did not come "
                                                  @"back after it was "
                                                  @"started.", nil));
    }
    if (error != NULL) {
        *error = wakeError;
    }
    return nil;
}

- (void)wakeObject:(DUStorageObject *)object
        completion:(void (^)(DUStorageObject *object, NSError *error))completion
{
    if (![self objectNeedsWake:object]) {
        completion(object, nil);
        return;
    }
    NSThread *worker = [[NSThread alloc] initWithBlock:^{
        @autoreleasepool {
            NSError *error = nil;
            DUStorageObject *fresh = [self wakeObject:object error:&error];
            void (^deliver)(void) = ^{
                completion(fresh, error);
            };
            [self performSelectorOnMainThread:@selector(runBlock:)
                                   withObject:deliver
                                waitUntilDone:NO];
        }
    }];
    worker.name = @"DU-Wake";
    [worker start];
}

- (void)runBlock:(void (^)(void))block
{
    block();
}

- (DUStorageCapabilities *)capabilitiesForObject:(DUStorageObject *)object
{
    // The model carries per-object capabilities; the platform-wide backend
    // report is exposed separately via -backendCapabilitiesReport.
    return object.capabilities;
}

- (NSDictionary *)backendCapabilitiesReport
{
    return [_backend capabilitiesReport];
}

// --- Refresh / reconcile -------------------------------------------------

/* One string over EVERY object in pre-order, with its parent, so that a
 * change of order, depth or membership shows as well as a change of state.
 * Comparing roots and child counts once froze the sidebar and let another
 * bridged drive of the same model pass for the one about to be erased.
 * Everything a pane shows or a button depends on has to be in here, otherwise
 * the change goes unnoticed. */
- (BOOL)differsFromSnapshot:(NSArray<DUStorageObject *> *)fresh
{
    return ![[self signatureOfObjects:_currentObjects]
        isEqualToString:[self signatureOfObjects:fresh]];
}

- (NSString *)signatureOfObjects:(NSArray<DUStorageObject *> *)roots
{
    NSMutableString *signature = [NSMutableString string];
    for (DUStorageObject *object in [self flattenObjects:roots]) {
        [signature appendFormat:@"\n%@<%@|%ld|%@|%@|", object.identifier,
                                object.parent.identifier ?: @"-",
                                (long)object.type, object.displayName,
                                object.backendPath];
        [self appendStateOfObject:object to:signature];
    }
    return signature;
}

- (void)appendStateOfObject:(DUStorageObject *)object
                         to:(NSMutableString *)state
{
    DUStorageCapabilities *caps = object.capabilities;
    const BOOL flags[] = {
        caps.canVerify, caps.canRepair, caps.canErase, caps.canPartition,
        caps.canResize, caps.canMount, caps.canUnmount, caps.canEject,
        caps.canBurn, caps.canBlankDisc, caps.canVerifyDisc,
        caps.canCreateImage, caps.canRestore, caps.canCreateRAID,
        caps.canRepairPermissions, caps.canConvertImage,
        caps.canResizeImage, caps.canToggleJournaling,
    };
    for (size_t i = 0; i < sizeof(flags) / sizeof(flags[0]); i++) {
        [state appendString:flags[i] ? @"1" : @"0"];
    }

    if ([object isKindOfClass:[DUStorageDevice class]]) {
        DUStorageDevice *device = (DUStorageDevice *)object;
        [state appendFormat:@"|%llu|%@|%ld|%@|%@|%d%d%d%d%d%d%d%d%d",
                            device.capacityBytes, device.partitionScheme,
                            (long)device.smartStatus, device.healthStatus,
                            device.connectionType,
                            device.partitionTableUnreadable,
                            device.mediumEjected, device.mediumUnchecked,
                            device.mediaPresent,
                            device.readOnly, device.removable,
                            device.ejectable, device.optical,
                            device.connectionIsInternal];
    } else if ([object isKindOfClass:[DUPartition class]]) {
        DUPartition *partition = (DUPartition *)object;
        [state appendFormat:@"|%ld|%llu|%llu|%@|%@|%@|%@|%@|%d%d",
                            (long)partition.index, partition.offsetBytes,
                            partition.sizeBytes, partition.partitionType,
                            partition.tableTypeCode, partition.partitionUUID,
                            partition.filesystemType, partition.name,
                            partition.readOnly, partition.bootable];
    } else if ([object isKindOfClass:[DUStorageVolume class]]) {
        DUStorageVolume *volume = (DUStorageVolume *)object;
        [state appendFormat:@"|%@|%@|%llu|%llu|%llu|%@|%d%d%d%d|%lu|%lu",
                            volume.filesystemType, volume.filesystemVariant,
                            volume.capacityBytes, volume.availableBytes,
                            volume.usedBytes, volume.mountPoint,
                            volume.mounted, volume.readOnly,
                            volume.ownersEnabled, volume.ownersEnabledKnown,
                            (unsigned long)volume.fileCount,
                            (unsigned long)volume.folderCount];
        if ([object isKindOfClass:[DUZFSVolume class]]) {
            [self appendZFSStateOfVolume:(DUZFSVolume *)object to:state];
        }
    } else if ([object isKindOfClass:[DUDiskImage class]]) {
        DUDiskImage *image = (DUDiskImage *)object;
        [state appendFormat:@"|%@|%@|%llu|%d%d%d%d|%@", image.path,
                            image.format, image.sizeBytes, image.compressed,
                            image.encrypted, image.readOnly, image.mounted,
                            image.backingVolume.identifier];
    } else if ([object isKindOfClass:[DUOpticalMedia class]]) {
        DUOpticalMedia *media = (DUOpticalMedia *)object;
        [state appendFormat:@"|%@|%@|%llu|%llu|%llu|%d%d", media.mediaType,
                            media.filesystemType, media.capacityBytes,
                            media.usedBytes, media.freeBytes, media.writable,
                            media.ejectable];
    } else if ([object isKindOfClass:[DURAIDSet class]]) {
        DURAIDSet *set = (DURAIDSet *)object;
        [state appendFormat:@"|%@|%llu|%@|%d", set.raidLevel,
                            set.capacityBytes, set.status, set.degraded];
        for (DUStorageDevice *member in set.members) {
            [state appendFormat:@"|%@", member.identifier];
        }
    } else if ([object isKindOfClass:[DUZFSPool class]]) {
        [self appendStateOfPool:(DUZFSPool *)object to:state];
    }
}

- (void)appendZFSStateOfVolume:(DUZFSVolume *)volume
                            to:(NSMutableString *)state
{
    [state appendFormat:@"|%@|%@|%@|%@|%g|%llu|%llu|%llu|%llu|%d%d%d%d%d%d%d",
                        volume.datasetName, volume.poolName,
                        volume.encryptionRoot, volume.origin,
                        volume.compressionRatio, volume.quotaBytes,
                        volume.reserveBytes, volume.snapshotBytes,
                        volume.ownBytes, volume.virtualDisk, volume.encrypted,
                        volume.locked, volume.usesPassword, volume.compressed,
                        volume.systemVolume, volume.bootEnvironment];
}

- (void)appendStateOfPool:(DUZFSPool *)pool to:(NSMutableString *)state
{
    [state appendFormat:@"|%@|%@|%d%d%d|%ld|%@|%llu|%llu|%llu|%@",
                        pool.poolName, pool.guid, pool.imported,
                        pool.readOnly, pool.holdsRunningSystem,
                        (long)pool.health, pool.statusText,
                        pool.capacityBytes, pool.availableBytes,
                        pool.usedBytes,
                        [pool.damagedFiles componentsJoinedByString:@","]];
    for (DUZFSDisk *disk in [pool flattenedDisks]) {
        [state appendFormat:@"|%@<%@:%@:%@:%ld:%@:%llu:%llu:%llu:%@",
                            disk.token, disk.parent.token, disk.kind,
                            disk.devicePath, (long)disk.health,
                            disk.stateWord, disk.readErrors,
                            disk.writeErrors, disk.checksumErrors, disk.note];
    }
    DUZFSScan *scan = pool.scan;
    [state appendFormat:@"|%d%d%d%d|%g|%@|%@|%llu|%@", scan.running,
                        scan.paused, scan.rebuilding, scan.canceled,
                        scan.fraction, scan.timeLeft, scan.finished,
                        scan.errors, scan.repaired];
}

// Pre-order flatten, iterative so it cannot retain-cycle under ARC.
- (NSArray<DUStorageObject *> *)flattenObjects:(NSArray<DUStorageObject *> *)roots
{
    NSMutableArray<DUStorageObject *> *all = [NSMutableArray array];
    NSMutableArray<DUStorageObject *> *work = [NSMutableArray array];
    for (DUStorageObject *root in [roots reverseObjectEnumerator]) {
        [work addObject:root];
    }
    while (work.count > 0) {
        DUStorageObject *object = work.lastObject;
        [work removeLastObject];
        [all addObject:object];
        for (DUStorageObject *child in [object.children reverseObjectEnumerator]) {
            [work addObject:child];
        }
    }
    return all;
}

// The window shows a partition and its volume as one row, the volume, so that
// has to offer what the backends only say of the partition.
- (void)shareCapabilitiesOfPartitionsIn:(NSArray<DUStorageObject *> *)roots
{
    for (DUStorageObject *root in roots) {
        for (DUStorageObject *row in [root flattenObjects]) {
            if (![row isKindOfClass:[DUPartition class]]) {
                continue;
            }
            DUStorageCapabilities *from = row.capabilities;
            DUStorageCapabilities *to =
                ((DUPartition *)row).volume.capabilities;
            to.canErase = to.canErase || from.canErase;
            to.canResize = to.canResize || from.canResize;
            to.canEject = to.canEject || from.canEject;
            to.canCreateImage = to.canCreateImage || from.canCreateImage;
            to.canCreateRAID = to.canCreateRAID || from.canCreateRAID;
        }
    }
}

- (BOOL)refreshWithError:(NSError **)error
{
    NSError *discoveryError = nil;
    NSArray *discovered = [_backend discoverStorageObjects:&discoveryError];
    if (discovered == nil) {
        if (error != nil) {
            *error = discoveryError ?:
                DUErrorMake(DUErrorDiscoveryFailed,
                            NSLocalizedString(@"Discovery failed", nil));
        }
        return NO;
    }
    [self shareCapabilitiesOfPartitionsIn:discovered];

    [_lock lock];
    /* Merge FIRST, then decide whether anything changed. Comparing against
     * the raw discovery result would report a change on every poll for a disk
     * an operation is busy with, reloading the browser for a difference the
     * merge then papers over. */
    NSArray<DUStorageObject *> *merged =
        [self carryingForwardBusyObjectsFrom:_currentObjects into:discovered];
    BOOL changed = [self differsFromSnapshot:merged];
    _currentObjects = [merged copy];
    [_lock unlock];

    if (changed) {
        // One coarse signal keeps controllers simple; they re-read the
        // snapshot instead of tracking incremental deltas. Observers drive
        // AppKit while callers refresh from worker threads (device monitor,
        // operation completion), so delivery must happen on the main
        // thread or the UI corrupts sporadically.
        [self performSelectorOnMainThread:@selector(postTopologyDidChange)
                               withObject:nil
                            waitUntilDone:NO];
    }
    return YES;
}

/* Keeps an object that an operation is working on visible in the snapshot.
 *
 * Discovery runs on a timer while a destructive operation is in flight, and
 * the very act of the operation can make the object briefly unreadable: a
 * whole-disk erase destroys the partition table, so one poll can find a disk
 * with no table and the next finds it whole again. Without this the row
 * disappears from the browser, -reloadWithPreferredSelection: cannot resolve
 * the selection and falls back to the FIRST device in the list, and the
 * Information panel then describes a different disk than the one being
 * erased. The user is left looking at one disk while the app destroys
 * another, and the next click acts on the wrong device.
 *
 * A busy object missing from the fresh tree is therefore carried forward with
 * its last known subtree, so the row and the selection survive the poll. The
 * next refresh after the lock is released replaces it with the real state.
 * Objects that are merely CHANGED while busy are not carried forward: their
 * row updates as normal, because the operation holds its own reference and
 * does not depend on the snapshot.
 *
 * Must be called with _lock held. */
- (NSArray<DUStorageObject *> *)carryingForwardBusyObjectsFrom:
        (NSArray<DUStorageObject *> *)current
                                                  into:
        (NSArray<DUStorageObject *> *)fresh
{
    if (_busyIdentifiers.count == 0 || current.count == 0) {
        return fresh;
    }

    // Index the fresh tree by identifier, so "is it still there?" is a
    // dictionary lookup rather than a walk per busy object.
    NSMutableSet<NSString *> *present = [NSMutableSet set];
    NSMutableArray<DUStorageObject *> *work = [NSMutableArray array];
    for (DUStorageObject *root in [fresh reverseObjectEnumerator]) {
        [work addObject:root];
    }
    while (work.count > 0) {
        DUStorageObject *object = work.lastObject;
        [work removeLastObject];
        if (object.identifier.length > 0) {
            [present addObject:object.identifier];
        }
        for (DUStorageObject *child in [object.children reverseObjectEnumerator]) {
            [work addObject:child];
        }
    }

    // Find each missing busy object in the current tree, together with the
    // parent it hung from, so it can be re-attached in the same place.
    NSMutableDictionary<NSString *, DUStorageObject *> *carried =
        [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, DUStorageObject *> *carriedParent =
        [NSMutableDictionary dictionary];
    NSMutableArray<DUStorageObject *> *pending = [NSMutableArray array];
    for (DUStorageObject *root in [current reverseObjectEnumerator]) {
        [pending addObject:root];
    }
    while (pending.count > 0) {
        DUStorageObject *object = pending.lastObject;
        [pending removeLastObject];
        if (object.identifier.length > 0 &&
            [_busyIdentifiers containsObject:object.identifier] &&
            ![present containsObject:object.identifier]) {
            carried[object.identifier] = object;
            carriedParent[object.identifier] = object.parent;
        }
        for (DUStorageObject *child in [object.children reverseObjectEnumerator]) {
            [pending addObject:child];
        }
    }
    if (carried.count == 0) {
        return fresh;
    }

    NSMutableArray<DUStorageObject *> *merged = [fresh mutableCopy];
    for (NSString *identifier in carried) {
        DUStorageObject *object = carried[identifier];
        DUStorageObject *parent = carriedParent[identifier];
        if (parent != nil && [present containsObject:parent.identifier]) {
            DUStorageObject *freshParent = nil;
            for (DUStorageObject *candidate in merged) {
                freshParent = [self firstObjectWithIdentifier:candidate
                                                       matching:parent.identifier];
                if (freshParent != nil) {
                    break;
                }
            }
            [freshParent addChild:object];
        } else {
            [merged addObject:object];
        }
    }
    return merged;
}

// Depth-first search for a descendant carrying `identifier`.
- (DUStorageObject *)firstObjectWithIdentifier:(DUStorageObject *)root
                                      matching:(NSString *)identifier
{
    if ([root.identifier isEqualToString:identifier]) {
        return root;
    }
    for (DUStorageObject *child in root.children) {
        DUStorageObject *hit = [self firstObjectWithIdentifier:child
                                                       matching:identifier];
        if (hit != nil) {
            return hit;
        }
    }
    return nil;
}

// Main-thread continuation of refreshWithError:; observers touch views.
- (void)postTopologyDidChange
{
    [[NSNotificationCenter defaultCenter]
        postNotificationName:DUStorageTopologyDidChangeNotification
                      object:self];
}

// --- Busy locks ----------------------------------------------------------

- (BOOL)isBusyIdentifier:(NSString *)identifier
{
    [_lock lock];
    BOOL busy = [_busyIdentifiers containsObject:identifier];
    [_lock unlock];
    return busy;
}

- (BOOL)acquireLock:(NSString *)identifier error:(NSError **)error
{
    NSParameterAssert(identifier.length > 0);
    [_lock lock];
    if ([_busyIdentifiers containsObject:identifier]) {
        [_lock unlock];
        if (error != nil) {
            *error = DUErrorMake(DUErrorDeviceBusy,
                                 [NSString stringWithFormat:NSLocalizedString(@"%@ is busy", nil),
                                            identifier]);
        }
        return NO;
    }
    [_busyIdentifiers addObject:identifier];
    [_lock unlock];
    return YES;
}

- (void)releaseLock:(NSString *)identifier
{
    if (identifier.length == 0) {
        return;
    }
    [_lock lock];
    [_busyIdentifiers removeObject:identifier];
    [_lock unlock];
}

// --- Observer fan-out ------------------------------------------------------

// Operations post their events on the main thread, so this runs there.
- (void)operationNotification:(NSNotification *)note
{
    DUOperation *operation = note.userInfo[kDUUserInfoOperationKey];
    NSString *operationId = operation.identifier;
    if (operationId.length == 0) {
        return;
    }

    BOOL terminal =
        [note.name isEqualToString:DUOperationDidFinishNotification] ||
        [note.name isEqualToString:DUOperationDidFailNotification];

    [_lock lock];
    NSString *resource = _operationLocks[operationId];
    DUCallbackPair *callbacks = _operationCallbacks[operationId];
    if (terminal) {
        [_operationLocks removeObjectForKey:operationId];
        [_operationCallbacks removeObjectForKey:operationId];
    }
    [_lock unlock];

    if (!terminal && callbacks.progress != nil &&
        [note.name isEqualToString:DUOperationDidUpdateNotification]) {
        callbacks.progress(operation.progress, operation.message);
    }

    if (terminal) {
        [self releaseLock:resource];
        NSError *error = note.userInfo[kDUUserInfoErrorKey];
        // A pool's scan results and a changed layout only show after a new
        // discovery, so the callback waits for it.
        if ([operation isKindOfClass:[DUZFSOperation class]] ||
            [DUZFSPool poolBehindObject:operation.primaryObject] != nil) {
            [self refreshThenComplete:callbacks.completion error:error];
        } else if (callbacks.completion != nil) {
            callbacks.completion(error);
        }
    }
}

- (void)refreshThenComplete:(void (^)(NSError *))completion
                      error:(NSError *)error
{
    NSThread *worker = [[NSThread alloc] initWithBlock:^{
        @autoreleasepool {
            NSError *refreshError = nil;
            if (![self refreshWithError:&refreshError]) {
                NSLog(@"DiskUtility: refresh failed: %@", refreshError);
            }
            if (completion != nil) {
                void (^deliver)(void) = ^{
                    completion(error);
                };
                [self performSelectorOnMainThread:@selector(runBlock:)
                                       withObject:deliver
                                    waitUntilDone:NO];
            }
        }
    }];
    worker.name = @"DU-Operation-Refresh";
    [worker start];
}

// --- Convenience starter -----------------------------------------------------

- (DUOperation *)repairObject:(DUStorageObject *)object
                   onProgress:(void (^)(double progress, NSString *message))progress
                 onCompletion:(void (^)(NSError *error))completion
                        error:(NSError **)error
{
    NSParameterAssert(object != nil);

    NSError *localError = nil;
    if (![self acquireLock:object.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DURepairOperation *operation =
        [[DURepairOperation alloc] initWithBackend:_backend object:object];
    return [self startOperation:operation
                   resourceIdentifier:object.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (DUOperation *)verifyObject:(DUStorageObject *)object
                   onProgress:(void (^)(double progress, NSString *message))progress
                 onCompletion:(void (^)(NSError *error))completion
                        error:(NSError **)error
{
    NSParameterAssert(object != nil);

    NSError *localError = nil;
    if (![self acquireLock:object.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUVerifyOperation *operation =
        [[DUVerifyOperation alloc] initWithBackend:_backend object:object];
    return [self startOperation:operation
                   resourceIdentifier:object.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (DUOperation *)createImageFromObject:(DUStorageObject *)object
                               options:(NSDictionary *)options
                            onProgress:(void (^)(double progress, NSString *message))progress
                          onCompletion:(void (^)(NSError *error))completion
                                 error:(NSError **)error
{
    NSParameterAssert(object != nil);

    if (![_backend respondsToSelector:@selector(createImageFromObject:options:progress:completion:)]) {
        if (error != nil) {
            *error = DUErrorMake(DUErrorUnsupportedOperation,
                                 NSLocalizedString(
                                     @"This backend cannot create images.",
                                     nil));
        }
        return nil;
    }

    NSError *localError = nil;
    if (![self acquireLock:object.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUCreateImageOperation *operation =
        [[DUCreateImageOperation alloc] initWithBackend:_backend
                                                 object:object
                                                options:options];

    return [self startOperation:operation
                   resourceIdentifier:object.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

// Shared tail of the starters: register bookkeeping, start
// the operation, unwind on failure. The lock on resourceIdentifier must
// already be held.
- (DUOperation *)startOperation:(DUOperation *)operation
                    resourceIdentifier:(NSString *)resourceIdentifier
                             onProgress:(void (^)(double, NSString *))progress
                           onCompletion:(void (^)(NSError *))completion
                                  error:(NSError **)error
{
    [_lock lock];
    _operationLocks[operation.identifier] = resourceIdentifier;
    if (progress != nil || completion != nil) {
        DUCallbackPair *pair = [[DUCallbackPair alloc] init];
        pair.progress = progress;
        pair.completion = completion;
        _operationCallbacks[operation.identifier] = pair;
    }
    [_lock unlock];

    NSError *localError = nil;
    if (![_operationManager startOperation:operation error:&localError]) {
        [_lock lock];
        [_operationLocks removeObjectForKey:operation.identifier];
        [_operationCallbacks removeObjectForKey:operation.identifier];
        [_lock unlock];
        [self releaseLock:resourceIdentifier];
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    return operation;
}

// Backend-verb availability gate shared by the image starters.
- (BOOL)imageVerbAvailable:(SEL)verb
                   message:(NSString *)message
                     error:(NSError **)error
{
    if ([_backend respondsToSelector:verb]) {
        return YES;
    }
    if (error != nil) {
        *error = DUErrorMake(DUErrorUnsupportedOperation, message);
    }
    return NO;
}

- (DUOperation *)convertImage:(DUStorageObject *)image
                       options:(NSDictionary *)options
                    onProgress:(void (^)(double, NSString *))progress
                  onCompletion:(void (^)(NSError *))completion
                         error:(NSError **)error
{
    NSParameterAssert(image != nil);

    if (![self imageVerbAvailable:@selector(convertImage:options:
                                                  progress:completion:)
                          message:NSLocalizedString(@"This backend cannot convert images.", nil)
                            error:error]) {
        return nil;
    }

    NSError *localError = nil;
    if (![self acquireLock:image.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUConvertImageOperation *operation =
        [[DUConvertImageOperation alloc] initWithBackend:_backend
                                                  object:image
                                                 options:options];
    return [self startOperation:operation
                   resourceIdentifier:image.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (DUOperation *)resizeImage:(DUStorageObject *)image
                      options:(NSDictionary *)options
                   onProgress:(void (^)(double, NSString *))progress
                 onCompletion:(void (^)(NSError *))completion
                        error:(NSError **)error
{
    NSParameterAssert(image != nil);

    if (![self imageVerbAvailable:@selector(resizeImage:options:
                                                  progress:completion:)
                          message:NSLocalizedString(@"This backend cannot resize images.", nil)
                            error:error]) {
        return nil;
    }

    NSError *localError = nil;
    if (![self acquireLock:image.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUResizeImageOperation *operation =
        [[DUResizeImageOperation alloc] initWithBackend:_backend
                                                 object:image
                                                options:options];
    return [self startOperation:operation
                   resourceIdentifier:image.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (DUOperation *)burnImage:(DUStorageObject *)image
                 toObject:(DUStorageObject *)opticalDrive
               onProgress:(void (^)(double, NSString *))progress
             onCompletion:(void (^)(NSError *))completion
                    error:(NSError **)error
{
    NSParameterAssert(image != nil);
    NSParameterAssert(opticalDrive != nil);

    if (![self imageVerbAvailable:@selector(burnImage:toObject:progress:
                                                      completion:)
                          message:NSLocalizedString(
                                      @"This backend cannot burn discs.",
                                      nil)
                            error:error]) {
        return nil;
    }

    // The drive is the exclusive resource; the image is only read.
    NSError *localError = nil;
    if (![self acquireLock:opticalDrive.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUBurnOperation *operation =
        [[DUBurnOperation alloc] initWithBackend:_backend
                                            image:image
                                     opticalDrive:opticalDrive];
    return [self startOperation:operation
                   resourceIdentifier:opticalDrive.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (DUOperation *)blankOpticalDisc:(DUStorageObject *)opticalDrive
                           options:(NSDictionary *)options
                        onProgress:(void (^)(double, NSString *))progress
                      onCompletion:(void (^)(NSError *))completion
                             error:(NSError **)error
{
    NSParameterAssert(opticalDrive != nil);

    if (![self imageVerbAvailable:@selector(blankOpticalDisc:
                                                    options:
                                                    progress:completion:)
                           message:NSLocalizedString(
                                       @"This backend cannot blank discs.",
                                       nil)
                             error:error]) {
        return nil;
    }

    NSError *localError = nil;
    if (![self acquireLock:opticalDrive.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUBlankDiscOperation *operation =
        [[DUBlankDiscOperation alloc] initWithBackend:_backend
                                         opticalDrive:opticalDrive
                                              options:options];
    return [self startOperation:operation
                   resourceIdentifier:opticalDrive.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (DUOperation *)verifyDisc:(DUStorageObject *)opticalDrive
               againstImage:(DUStorageObject *)image
                  onProgress:(void (^)(double, NSString *))progress
                onCompletion:(void (^)(NSError *))completion
                       error:(NSError **)error
{
    NSParameterAssert(opticalDrive != nil);
    NSParameterAssert(image != nil);

    if (![self imageVerbAvailable:@selector(verifyDisc:
                                                   againstImage:
                                                   progress:completion:)
                           message:NSLocalizedString(
                                       @"This backend cannot verify discs.",
                                       nil)
                             error:error]) {
        return nil;
    }

    // The drive is the exclusive resource; the image is only read.
    NSError *localError = nil;
    if (![self acquireLock:opticalDrive.identifier error:&localError]) {
        if (error != nil) {
            *error = localError;
        }
        return nil;
    }

    DUVerifyDiscOperation *operation =
        [[DUVerifyDiscOperation alloc] initWithBackend:_backend
                                         opticalDrive:opticalDrive
                                                image:image];
    return [self startOperation:operation
                   resourceIdentifier:opticalDrive.identifier
                           onProgress:progress
                         onCompletion:completion
                                error:error];
}

- (NSArray<NSDictionary *> *)imageCreationFormats
{
    if ([_backend respondsToSelector:@selector(imageCreationFormats)]) {
        return [(id)_backend imageCreationFormats] ?: @[];
    }
    return @[];
}

// --- Backend passthrough --------------------------------------------------

#pragma mark - ZFS

- (id<DUZFSManaging>)zfs
{
    if (![_backend conformsToProtocol:@protocol(DUZFSManaging)]) {
        return nil;
    }
    id<DUZFSManaging> zfs = (id<DUZFSManaging>)_backend;
    return [zfs zfsAvailable] ? zfs : nil;
}

- (DUOperation *)performZFSAction:(DUZFSAction *)action
                       onProgress:(void (^)(double, NSString *))progress
                     onCompletion:(void (^)(NSError *))completion
                            error:(NSError **)error
{
    NSParameterAssert(action != nil);

    id<DUZFSManaging> zfs = [self zfs];
    if (zfs == nil) {
        if (error != NULL) {
            *error = DUErrorMake(DUErrorUnsupportedOperation,
                                 NSLocalizedString(@"ZFS is not available on "
                                                   @"this system.", nil));
        }
        return nil;
    }
    DUStorageObject *resource = action.target ?: action.devices.firstObject;
    if (![self acquireLock:resource.identifier error:error]) {
        return nil;
    }
    DUZFSOperation *operation =
        [[DUZFSOperation alloc] initWithBackend:zfs action:action];
    return [self startOperation:operation
             resourceIdentifier:resource.identifier
                     onProgress:progress
                   onCompletion:completion
                          error:error];
}

- (NSArray<NSDictionary *> *)supportedFormatsForObject:(DUStorageObject *)object
{
    // Optional protocol method; absence means "no formats offered".
    if ([_backend respondsToSelector:@selector(supportedFormatsForObject:)]) {
        return [(id)_backend supportedFormatsForObject:object] ?: @[];
    }
    return @[];
}

- (NSArray<NSDictionary *> *)eraseSecurityOptions
{
    // The pinned protocol defines no query method, so the standard choices
    // are derived from the shared constants here.
    return @[
        @{ kDUEraseSecurityMethodKey : kDUEraseMethodStandardKey },
        @{ kDUEraseSecurityMethodKey : kDUEraseMethodZerosKey },
    ];
}

@end
