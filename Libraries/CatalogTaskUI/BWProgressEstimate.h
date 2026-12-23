/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How far a build got and how long it will still take, from the number of
 * files compiled so far. The progress window shows what this says, so the
 * rate is smoothed: an estimate that jumps with every file reads as noise.
 * The wording follows the file manager's progress window, so a build reads
 * like a copy. */
@interface BWProgressEstimate : NSObject

- (instancetype)initWithTotal:(double)total startTime:(NSTimeInterval)start;

/* The total can grow while the build runs: each library the project
 * bundles adds its files once it is found. */
@property (nonatomic) double total;

@property (nonatomic, readonly) double done;

/* Counts never go back: a file compiled twice must not make the bar jump
 * backwards. */
- (void)setDone:(double)done atTime:(NSTimeInterval)now;

/* Negative while there is not enough to go on yet. */
- (NSTimeInterval)secondsRemaining;

/* "About 5 seconds", "About a minute", "About 3 hours"; nil while the time
 * left is unknown (negative). */
+ (NSString *)descriptionOfSecondsRemaining:(NSTimeInterval)seconds;

/* "12 of 340 files - About 30 seconds", the time left out while it is
 * unknown (negative). */
+ (NSString *)descriptionOfFiles:(NSInteger)done
                         ofTotal:(NSInteger)total
                secondsRemaining:(NSTimeInterval)seconds;

/* "12 MB of 198 MB downloaded - About 30 seconds", or "12 MB downloaded"
 * when the total is not known (0). Both amounts have the unit of the total,
 * so that they can be compared. */
+ (NSString *)descriptionOfBytes:(long long)done
                         ofTotal:(long long)total
                secondsRemaining:(NSTimeInterval)seconds;

@end
