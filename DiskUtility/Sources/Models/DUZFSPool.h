/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUStorageObject.h"

typedef NS_ENUM(NSInteger, DUZFSHealth) {
    DUZFSHealthUnknown = 0,
    DUZFSHealthOnline,
    DUZFSHealthDegraded,   // works, but a disk is missing or damaged
    DUZFSHealthFaulted,    // FAULTED, UNAVAIL, SUSPENDED, REMOVED
    DUZFSHealthOffline,    // turned off by the user
};

// One line of the pool's disk tree: a group (mirror, parity set, spares...)
// or a disk in it.
@interface DUZFSDisk : NSObject
// The word zpool knows it by: a path, "mirror-0", or the numeric guid of a
// disk that is gone. This is what commands take, never displayName.
@property (nonatomic, copy) NSString *token;
// "disk", "mirror", "raidz1", "raidz2", "raidz3", "draid", "replacing",
// "spare" (a group in use), or "logs", "cache", "spares", "special", "dedup".
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, copy) NSString *devicePath;   // nil for groups
// The name of the whole disk this is on, as the sidebar shows it.
@property (nonatomic, copy) NSString *diskName;
@property (nonatomic) DUZFSHealth health;
@property (nonatomic, copy) NSString *stateWord;    // "ONLINE", "AVAIL"...
@property (nonatomic) unsigned long long readErrors;
@property (nonatomic) unsigned long long writeErrors;
@property (nonatomic) unsigned long long checksumErrors;
@property (nonatomic, copy) NSString *note;         // "was /dev/sdb1", "(resilvering)"
@property (nonatomic, weak) DUZFSDisk *parent;
@property (nonatomic, copy) NSArray<DUZFSDisk *> *children;
- (BOOL)isGroup;
// Localized: "Mirrored Set", "Parity Set (1 disk may fail)", "Spare Disks"...
- (NSString *)displayName;
// Localized: "Online", "Missing", "Turned Off", "Rebuilding"...
- (NSString *)localizedStatus;
@end

// What `zpool status` says about checking and rebuilding.
@interface DUZFSScan : NSObject
@property (nonatomic) BOOL running;
@property (nonatomic) BOOL paused;
@property (nonatomic) BOOL rebuilding;              // resilver, not scrub
@property (nonatomic) double fraction;              // 0..1 while running
@property (nonatomic, copy) NSString *timeLeft;     // zpool's words or nil
@property (nonatomic, copy) NSString *finished;     // date text or nil
@property (nonatomic, strong) NSDate *finishedDate; // the same, read
@property (nonatomic) unsigned long long errors;
@property (nonatomic, copy) NSString *repaired;     // "0B"
@property (nonatomic) BOOL canceled;
@end

// A storage pool: a top-level row of the sidebar whose children are
// DUZFSVolume objects sharing its free space.
@interface DUZFSPool : DUStorageObject
@property (nonatomic, copy) NSString *poolName;
@property (nonatomic, copy) NSString *guid;
// NO for a pool found on a disk but not in use ("ejected"); it has no
// volumes then and Mount puts it back into use.
@property (nonatomic) BOOL imported;
@property (nonatomic) BOOL readOnly;
@property (nonatomic) DUZFSHealth health;
@property (nonatomic, copy) NSString *statusText;   // "status:" paragraph or nil
// Usable space, parity and mirrors already taken off.
@property (nonatomic) unsigned long long capacityBytes;
@property (nonatomic) unsigned long long availableBytes;
@property (nonatomic) unsigned long long usedBytes;
@property (nonatomic, copy) NSArray<DUZFSDisk *> *disks;  // top level of the tree
@property (nonatomic, strong) DUZFSScan *scan;
@property (nonatomic, copy) NSArray<NSString *> *damagedFiles;
@property (nonatomic) BOOL holdsRunningSystem;       // "/" is on it
// Its volumes could not be listed, so nothing on it is known.
@property (nonatomic) BOOL unreadable;
- (instancetype)initWithIdentifier:(NSString *)identifier;
- (NSArray<DUZFSDisk *> *)flattenedDisks;            // pre-order, groups too
- (NSArray<NSString *> *)devicePaths;                // leaves only
// Localized: "Single Disk", "Mirrored", "Striped", "Striped with Parity"...
- (NSString *)localizedLayout;
- (NSString *)localizedHealth;                       // "Healthy", "Degraded"...
// What a person should know and do, most urgent first, in whole localized
// sentences that name the disks and the tab to go to. Empty when all is well.
// Covers: failed, missing or turned off disks (and whether the data is still
// safe), a running rebuild, damaged files, errors counted on a disk that
// still works, no check for over 35 days or never, less than 10 % free.
- (NSArray<NSString *> *)adviceAtDate:(NSDate *)now;
+ (DUZFSPool *)poolOfObject:(DUStorageObject *)object; // self or ancestor, nil if none
// Also the pool a disk or partition is a part of: what the user does to
// such a row (mount, check, repair) is meant for its pool.
+ (DUZFSPool *)poolBehindObject:(DUStorageObject *)object;
@end
