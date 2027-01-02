/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "DUStorageBackend.h"
#import "DUZFSAction.h"

// Adds ZFS to the backend of any platform. Everything that is not ZFS goes
// to the wrapped backend unchanged; the optional methods it lacks stay
// missing here (-respondsToSelector: answers for it).
@interface DUZFSStorageBackend : NSObject <DUStorageBackend, DUZFSManaging>
@property (nonatomic, strong, readonly) id<DUStorageBackend> wrappedBackend;
- (instancetype)initWithBackend:(id<DUStorageBackend>)backend NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
// For the next mount of a pool only: take it over although another system
// used it last (the mount failed with userInfo DUZFSNeedsForce before).
@property (atomic) BOOL takeOverPools;
// Puts pools into a discovered tree: marks the disks and partitions they
// are made of, adds the pool rows. For tests; discovery calls it.
- (NSArray<DUStorageObject *> *)mergePools:(NSArray<DUZFSPool *> *)pools
                                  intoTree:(NSArray<DUStorageObject *> *)roots;
@end
