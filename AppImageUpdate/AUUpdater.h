/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "AUHelper.h"
#import "AURequest.h"
#import "AUSignature.h"

typedef NS_ENUM(NSInteger, AUOutcome) {
    AUOutcomeUpToDate,
    AUOutcomeUpdated,
    /* Updated, but the signature needs the user's word: keep or -revert. */
    AUOutcomeUpdatedUnsigned,
    AUOutcomeUpdatedOtherKey,
    AUOutcomeFailed
};

/* Does one update from start to end. -update waits, so call it on a
   background thread; the blocks are called on that thread. */
@interface AUUpdater : NSObject

- (instancetype)initWithRequest:(AURequest *)request helper:(AUHelper *)helper;

@property (nonatomic, copy) void (^statusChanged)(NSString *status);
/* The fraction is 1 only once the new file and its name are on the disk. */
@property (nonatomic, copy) void (^progressChanged)(double fraction, long long length);
@property (nonatomic, copy) void (^log)(NSString *line);

- (AUOutcome)update;

/* The new file, after an update. */
@property (nonatomic, readonly) NSString *resultPath;
/* Where the previous version is now, nil when it was not there. */
@property (nonatomic, readonly) NSString *previousPath;
/* Why -update failed. */
@property (nonatomic, readonly) NSError *error;

/* Removes the new file and puts the previous version back. */
- (BOOL)revert;

/* Stops -update as soon as possible; from any thread. */
- (void)cancel;

@end
