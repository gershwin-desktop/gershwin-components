/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUStorageVolume.h"

// A ZFS file system or virtual disk as a volume of its pool. Its type is
// DUStorageObjectTypeVolume, so everything that handles volumes works.
// Inherited metrics: capacityBytes = quota or used + available;
// usedBytes = all it holds, snapshots and nested volumes included.
@interface DUZFSVolume : DUStorageVolume
@property (nonatomic, copy) NSString *datasetName;   // "tank/Photos"
@property (nonatomic, copy) NSString *poolName;
@property (nonatomic) BOOL virtualDisk;              // zvol, never mounted
@property (nonatomic) BOOL encrypted;
@property (nonatomic) BOOL locked;                   // key not loaded
// The dataset whose password unlocks this one; itself or an ancestor.
@property (nonatomic, copy) NSString *encryptionRoot;
// NO when the key comes from a file: there is no password to ask for then.
@property (nonatomic) BOOL usesPassword;
@property (nonatomic) BOOL compressed;
@property (nonatomic) double compressionRatio;       // 1.0 = none
@property (nonatomic) unsigned long long quotaBytes;    // 0 = none
@property (nonatomic) unsigned long long reserveBytes;  // 0 = none
@property (nonatomic) unsigned long long snapshotBytes; // held by snapshots only
@property (nonatomic) unsigned long long ownBytes;      // without nested and snapshots
@property (nonatomic, copy) NSString *origin;        // snapshot it was copied from
// Holds the running system or a folder it needs ("/", "/usr", "/var"...):
// never unmounted, erased, renamed or deleted from here.
@property (nonatomic) BOOL systemVolume;
@property (nonatomic) BOOL bootEnvironment;          // mountpoint "/"
@end

@interface DUZFSSnapshot : NSObject
@property (nonatomic, copy) NSString *fullName;      // "tank/Photos@before"
@property (nonatomic, copy) NSString *name;          // "before"
@property (nonatomic, strong) NSDate *creationDate;
@property (nonatomic) unsigned long long uniqueBytes;     // freed by deleting it
@property (nonatomic) unsigned long long referencedBytes; // size of its contents
@property (nonatomic) NSUInteger holdCount;
@property (nonatomic, copy) NSArray<NSString *> *clones;  // volumes made from it
@end
