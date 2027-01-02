/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

// Shared between the files that implement DUZFSStorageBackend.

#import "DUZFSStorageBackend.h"

#import "DUErrors.h"
#import "DUPartition.h"
#import "DUProcessRunner.h"
#import "DUStorageDevice.h"
#import "DUZFSParser.h"

typedef void (^DUZFSProgress)(double progress, NSString *message);
typedef BOOL (^DUZFSCancel)(void);

// The folder in which the wrapped backends mount volumes.
extern NSString *const kDUZFSMediaDirectory;

NSError *DUZFSCancelledError(void);
BOOL DUZFSIsCancelled(DUZFSCancel cancel);
// Progress of one step as the part from..from+span of the whole.
DUZFSProgress DUZFSSubProgress(DUZFSProgress progress, double from, double span);
BOOL DUZFSIsZFSPartition(DUStorageObject *object);
NSString *DUZFSCanonicalPath(NSString *path);

@interface DUZFSStorageBackend ()
@property (atomic, copy) DUZFSCancel checkCancel;
// Identifiers of the disks and partitions the last discovery found in use.
@property (atomic, copy) NSSet<NSString *> *usedIdentifiers;
// Names of pools found on disks but not in use.
@property (atomic, copy) NSArray<NSString *> *ejectedPoolNames;
@property (atomic) BOOL poolsWereRead;
// Disks and partitions that may hold a pool only administrators can read.
@property (atomic, copy) NSSet<NSString *> *unidentifiedIdentifiers;

- (void)spawn:(void (^)(void))work;

// Runs a tool as an ordinary user; nil when it could not be run.
- (DUProcessResult *)read:(NSString *)tool arguments:(NSArray<NSString *> *)arguments
                    error:(NSError **)error;
// Runs a tool with administrator rights. input goes to standard input.
- (DUProcessResult *)privileged:(NSString *)tool
                      arguments:(NSArray<NSString *> *)arguments
                          input:(NSString *)input
                          error:(NSError **)error;
// The same, nil on success and otherwise the error the user sees.
- (NSError *)run:(NSString *)tool arguments:(NSArray<NSString *> *)arguments
         failure:(NSString *)failure;
- (NSError *)run:(NSString *)tool arguments:(NSArray<NSString *> *)arguments
           input:(NSString *)input failure:(NSString *)failure;
- (NSError *)errorFromResult:(DUProcessResult *)result
                      failure:(NSString *)failure;

// Pools in use with their disks and volumes. nil with error when it cannot be
// told whether there are any, an empty array when there are none.
- (NSArray<DUZFSPool *> *)importedPools:(NSError **)error;
// One of them by name, nil with error.
- (DUZFSPool *)freshPoolNamed:(NSString *)name error:(NSError **)error;
// nil when no disk of object (or of what contains it or is on it) belongs to a
// pool in use or to the swap space; the refusal otherwise. Reads zpool status
// again, whatever the capabilities say.
- (NSError *)refusalForObject:(DUStorageObject *)object;
// The pools in use that have a disk in object or around it.
- (NSArray<DUZFSPool *> *)poolsUsing:(DUStorageObject *)object
                             inPools:(NSArray<DUZFSPool *> *)pools;
- (void)applyCapabilitiesToPool:(DUZFSPool *)pool;
// Whether a partition of this disk belongs to a pool, known by name or not.
- (BOOL)hasPoolPartition:(DUStorageObject *)disk;
- (NSError *)missingToolsError;

// The object of the same identifier in a fresh discovery of the wrapped
// backend.
- (DUStorageObject *)rediscover:(NSString *)identifier;
@end

@interface DUZFSStorageBackend (Pools)
// Waits for work that reports its end through a block.
- (NSError *)await:(void (^)(void (^done)(NSError *error)))start;
// Turns a disk or partition into a node a pool can be made on: a disk gets one
// partition. Everything on it is lost.
- (NSString *)prepareObject:(DUStorageObject *)object name:(NSString *)name
                     cancel:(DUZFSCancel)cancel
                   progress:(DUZFSProgress)progress
                      error:(NSError **)error;
// Makes a pool with one volume on prepared nodes; the name finally used.
- (NSString *)createPoolNamed:(NSString *)name layout:(NSString *)layout
                        nodes:(NSArray<NSString *> *)nodes
                     password:(NSString *)password
                        error:(NSError **)error;
- (void)eraseAsked:(DUStorageObject *)object options:(NSDictionary *)options
          progress:(DUZFSProgress)progress
        completion:(void (^)(NSError *error))completion;
- (void)partitionAsked:(DUStorageObject *)device
              withPlan:(DUPartitionPlan *)plan
              progress:(DUZFSProgress)progress
            completion:(void (^)(NSError *error))completion;
- (void)eraseAsZFSObject:(DUStorageObject *)object
                 options:(NSDictionary *)options
                progress:(DUZFSProgress)progress
              completion:(void (^)(NSError *error))completion;
- (NSError *)eraseVolume:(DUZFSVolume *)volume options:(NSDictionary *)options
                progress:(DUZFSProgress)progress;
// Gives the new, empty folder of a volume to the user who runs the program.
// Not nil when a volume of this name would be mounted over something.
- (NSError *)folderProblemForDataset:(NSString *)name;
- (NSError *)giveToUser:(NSString *)datasetName;
- (BOOL)datasetExists:(NSString *)name;
// A sentence naming the copies that keep dataset or a volume in it from being
// removed, nil when there are none.
- (NSString *)cloneProblemBelow:(NSString *)dataset error:(NSError **)error;
// "property=value" of what the user set on the volume itself.
- (NSArray<NSString *> *)localSettingsOf:(NSString *)dataset
                                   error:(NSError **)error;
@end

@interface DUZFSStorageBackend (Volumes)
- (void)mountAsked:(DUStorageObject *)object
        completion:(void (^)(NSError *error, NSString *mountPoint))completion;
- (void)unmountAsked:(DUStorageObject *)object
          completion:(void (^)(NSError *error))completion;
- (void)ejectAsked:(DUStorageObject *)object
        completion:(void (^)(NSError *error))completion;
- (void)restoreAsked:(DUStorageObject *)source
         destination:(DUStorageObject *)destination
             options:(NSDictionary *)options
            progress:(DUZFSProgress)progress
          completion:(void (^)(NSError *error))completion;
- (void)checkObject:(DUStorageObject *)object repair:(BOOL)repair
           progress:(DUZFSProgress)progress
         completion:(void (^)(NSError *error))completion;
- (NSError *)importPool:(DUZFSPool *)pool mountPoint:(NSString **)mountPoint;
- (NSError *)mountDataset:(NSString *)name mountPoint:(NSString **)mountPoint;
// Unmounts the volume and everything mounted inside it.
- (NSError *)unmountVolume:(NSString *)datasetName inPool:(DUZFSPool *)pool;
- (NSError *)exportPool:(NSString *)poolName;
- (NSError *)renameVolume:(NSString *)datasetName to:(NSString *)renamed
                   inPool:(DUZFSPool *)pool;
// Removes empty mount folders below the media folder, deepest first.
- (void)removeEmptyFolders:(NSArray<NSString *> *)folders;
- (NSError *)checkPool:(NSString *)name repair:(BOOL)repair
                cancel:(DUZFSCancel)cancel progress:(DUZFSProgress)progress;
@end

@interface DUZFSStorageBackend (Actions)
- (void)performAsked:(DUZFSAction *)action progress:(DUZFSProgress)progress
          completion:(void (^)(NSError *error))completion;
@end
