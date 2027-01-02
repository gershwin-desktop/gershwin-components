/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class DUZFSPool;
@class DUZFSVolume;
@class DUZFSSnapshot;
@class DUZFSDisk;
@class DUStorageObject;

// Format identifiers the Erase and Partition panes get for ZFS.
extern NSString *const kDUZFSFormat;            // "zfs"
extern NSString *const kDUZFSEncryptedFormat;   // "zfs-encrypted"
// Erase and partition options key: the password of an encrypted volume.
extern NSString *const kDUZFSPasswordKey;

// RAID types of a new pool.
extern NSString *const kDUZFSLayoutStripe;      // "stripe", also one disk
extern NSString *const kDUZFSLayoutMirror;      // "mirror"
extern NSString *const kDUZFSLayoutParity1;     // "raidz1"
extern NSString *const kDUZFSLayoutParity2;     // "raidz2"
extern NSString *const kDUZFSLayoutParity3;     // "raidz3"

typedef NS_ENUM(NSInteger, DUZFSActionKind) {
    DUZFSActionCreatePool = 0,
    DUZFSActionDeletePool,
    DUZFSActionAddVolume,
    DUZFSActionDeleteVolume,        // nested volumes and snapshots too
    DUZFSActionChangeVolume,        // name, quota, reserve, compression
    DUZFSActionUnlockVolume,        // and mount
    DUZFSActionLockVolume,          // unmount and forget the key
    DUZFSActionChangePassword,
    DUZFSActionTakeSnapshot,
    DUZFSActionDeleteSnapshots,
    DUZFSActionRestoreSnapshot,     // newer snapshots are lost
    DUZFSActionCopySnapshot,        // new volume from a snapshot (clone)
    DUZFSActionAddSpace,            // new disks as another set
    DUZFSActionMirrorDisk,          // second copy of an existing disk
    DUZFSActionReplaceDisk,
    DUZFSActionRemoveDisk,
    DUZFSActionTurnDiskOff,
    DUZFSActionTurnDiskOn,
    DUZFSActionAddSpare,            // takes over by itself when a disk fails
};

// One ZFS command as the user asked for it. Controllers make it, the
// storage manager runs it as a DUZFSOperation, a DUZFSManaging backend
// carries it out. Immutable apart from cancelCheck.
@interface DUZFSAction : NSObject
@property (nonatomic, readonly) DUZFSActionKind kind;
@property (nonatomic, strong, readonly) DUStorageObject *target; // pool or volume, nil for CreatePool
@property (nonatomic, copy, readonly) NSString *name;       // new name
@property (nonatomic, copy, readonly) NSString *layout;
@property (nonatomic, copy, readonly) NSArray<DUStorageObject *> *devices; // disks or partitions
@property (nonatomic, strong, readonly) DUZFSDisk *disk;
@property (nonatomic, copy, readonly) NSArray<DUZFSSnapshot *> *snapshots;
@property (nonatomic, copy, readonly) NSString *password;   // new password; nil = not encrypted
@property (nonatomic, readonly) unsigned long long quotaBytes;
@property (nonatomic, readonly) unsigned long long reserveBytes;
@property (nonatomic, readonly) BOOL compressed;
@property (nonatomic, copy) BOOL (^cancelCheck)(void);

+ (instancetype)createPoolNamed:(NSString *)name layout:(NSString *)layout
                        devices:(NSArray<DUStorageObject *> *)devices
                       password:(NSString *)passwordOrNil;
+ (instancetype)deletePool:(DUZFSPool *)pool;
// parent is a pool or, for a nested volume, a volume.
+ (instancetype)addVolumeNamed:(NSString *)name to:(DUStorageObject *)parent
                         quota:(unsigned long long)quota
                       reserve:(unsigned long long)reserve
                    compressed:(BOOL)compressed
                      password:(NSString *)passwordOrNil;
+ (instancetype)deleteVolume:(DUZFSVolume *)volume;
+ (instancetype)changeVolume:(DUZFSVolume *)volume name:(NSString *)name
                       quota:(unsigned long long)quota
                     reserve:(unsigned long long)reserve
                  compressed:(BOOL)compressed;
+ (instancetype)unlockVolume:(DUZFSVolume *)volume password:(NSString *)password;
+ (instancetype)lockVolume:(DUZFSVolume *)volume;
+ (instancetype)changePasswordOfVolume:(DUZFSVolume *)volume to:(NSString *)password;
+ (instancetype)takeSnapshotNamed:(NSString *)name of:(DUZFSVolume *)volume;
+ (instancetype)deleteSnapshots:(NSArray<DUZFSSnapshot *> *)snapshots of:(DUZFSVolume *)volume;
+ (instancetype)restoreVolume:(DUZFSVolume *)volume toSnapshot:(DUZFSSnapshot *)snapshot;
+ (instancetype)copySnapshot:(DUZFSSnapshot *)snapshot of:(DUZFSVolume *)volume
               toVolumeNamed:(NSString *)name;
+ (instancetype)addSpaceToPool:(DUZFSPool *)pool devices:(NSArray<DUStorageObject *> *)devices;
+ (instancetype)addSpareToPool:(DUZFSPool *)pool device:(DUStorageObject *)device;
+ (instancetype)mirrorDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool with:(DUStorageObject *)device;
+ (instancetype)replaceDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool with:(DUStorageObject *)device;
+ (instancetype)removeDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool;
+ (instancetype)turnDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool on:(BOOL)on;

// Localized, for the operation strip and the log: "Take Snapshot of Photos".
- (NSString *)title;

// nil when name can be given to a pool (forPool) or volume; otherwise a
// localized sentence that says what is wrong with it.
+ (NSString *)problemWithName:(NSString *)name forPool:(BOOL)forPool;
// nil when OK; ZFS wants at least 8 characters.
+ (NSString *)problemWithPassword:(NSString *)password;
// Fewest disks a layout works with (1, 2, 3, 4, 5).
+ (NSUInteger)minimumDisksForLayout:(NSString *)layout;
// Space files can use, before ZFS's own small reserve. 0 when too few disks.
+ (unsigned long long)usableBytesForLayout:(NSString *)layout
                                 diskSizes:(NSArray<NSNumber *> *)sizes;
@end

// Adopted by backends that can manage ZFS. Controllers ask
// -[DUStorageManager zfs], which is nil where there is no ZFS.
@protocol DUZFSManaging <NSObject>
// NO while the zpool and zfs tools are missing.
- (BOOL)zfsAvailable;
// Blocks; worker threads only. Oldest first. nil with error on failure.
- (NSArray<DUZFSSnapshot *> *)snapshotsOfVolume:(DUZFSVolume *)volume
                                          error:(NSError **)error;
// Folder to browse a snapshot in, nil when its volume is not mounted.
- (NSString *)folderOfSnapshot:(DUZFSSnapshot *)snapshot of:(DUZFSVolume *)volume;
// Disks and partitions that could join a pool now: not in use by a pool,
// nothing mounted, not read-only, at least 64 MB. Out of the given tree.
- (NSArray<DUStorageObject *> *)usableDevicesIn:(NSArray<DUStorageObject *> *)roots;
// Callbacks arrive on any thread, completion exactly once.
- (void)performAction:(DUZFSAction *)action
             progress:(void (^)(double progress, NSString *message))progress
           completion:(void (^)(NSError *error))completion;
@end
