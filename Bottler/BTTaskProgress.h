/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class BWProgressEstimate;

/** What the progress row shows at one moment; never changes. */
@interface BTTaskPicture : NSObject
{
    NSString *_status;
    double _fraction;
    BOOL _offersInstallerEnd;
}

@property (nonatomic, readonly) NSString *status;
/** 0 to 1, or below zero while there is no telling how much is left. */
@property (nonatomic, readonly) double fraction;
/** Whether the person may say that the installer is finished. */
@property (nonatomic, readonly) BOOL offersInstallerEnd;

@end

/**
 * Turns what a task tells into pictures for the progress row, and only as
 * many as one can see: a download reports far more often than the row
 * changes.  Used on the thread of the task alone.
 */
@interface BTTaskProgress : NSObject
{
    NSString *_status;
    BWProgressEstimate *_estimate;
    BTTaskPicture *_picture;
    NSTimeInterval _pictureTime;
    BOOL _installerIsShown;
}

- (BTTaskPicture *)pictureForStatus:(NSString *)status;
- (BTTaskPicture *)pictureForInstallerShown:(BOOL)isShown;
/** nil when the row would look the same or changed a moment ago. */
- (BTTaskPicture *)pictureForDownload:(long long)done of:(long long)total atTime:(NSTimeInterval)now;

@end
