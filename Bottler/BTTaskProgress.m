/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTaskProgress.h"
#import "BWProgressEstimate.h"

/* The bar is less than this many points wide. */
static const long long barSteps = 400;
/* Seconds between two pictures of a download. */
static const NSTimeInterval shortestInterval = 0.2;

@implementation BTTaskPicture

@synthesize status = _status;
@synthesize fraction = _fraction;
@synthesize offersInstallerEnd = _offersInstallerEnd;

- (id)initWithStatus:(NSString *)status fraction:(double)fraction offersInstallerEnd:(BOOL)offersInstallerEnd
{
    self = [super init];
    if (self != nil) {
        _status = [status copy];
        _fraction = fraction;
        _offersInstallerEnd = offersInstallerEnd;
    }
    return self;
}

- (void)dealloc
{
    [_status release];
    [super dealloc];
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[BTTaskPicture class]]) {
        return NO;
    }
    BTTaskPicture *picture = other;
    return [_status isEqual:[picture status]] && _fraction == [picture fraction]
        && _offersInstallerEnd == [picture offersInstallerEnd];
}

- (NSUInteger)hash
{
    return [_status hash];
}

@end

@implementation BTTaskProgress

- (void)dealloc
{
    [_status release];
    [_estimate release];
    [_picture release];
    [super dealloc];
}

- (BTTaskPicture *)pictureWithStatus:(NSString *)status fraction:(double)fraction
{
    [_picture release];
    _picture = [[BTTaskPicture alloc] initWithStatus:status fraction:fraction offersInstallerEnd:_installerIsShown];
    return [[_picture retain] autorelease];
}

- (BTTaskPicture *)pictureForStatus:(NSString *)status
{
    [_status autorelease];
    _status = [status copy];
    /* The next download starts anew. */
    [_estimate release];
    _estimate = nil;
    return [self pictureWithStatus:_status fraction:-1];
}

- (BTTaskPicture *)pictureForInstallerShown:(BOOL)isShown
{
    _installerIsShown = isShown;
    return [self pictureWithStatus:isShown
        ? NSLocalizedString(@"Follow the steps in the installer's window.", @"Status while an installer shows its windows")
        : _status fraction:-1];
}

- (BTTaskPicture *)pictureForDownload:(long long)done of:(long long)total atTime:(NSTimeInterval)now
{
    /* Nothing of nothing is a task that waits for another one. */
    if (done <= 0 && total <= 0) {
        return nil;
    }
    /* Servers can be wrong about the size. */
    if (done > total) {
        total = 0;
    }
    BOOL isFirst = _estimate == nil;
    if (isFirst) {
        _estimate = [[BWProgressEstimate alloc] initWithTotal:(double)total startTime:now];
    }
    [_estimate setDone:(double)done atTime:now];
    BOOL isComplete = total > 0 && done == total;
    if (!isFirst && !isComplete && now - _pictureTime < shortestInterval) {
        return nil;
    }
    double fraction = total > 0 && !isComplete ? (double)((long long)[_estimate done] * barSteps / total) / barSteps : -1;
    NSString *status = isComplete
        ? NSLocalizedString(@"Checking what was downloaded...", @"Status, the download is complete")
        : [BWProgressEstimate descriptionOfBytes:done ofTotal:total secondsRemaining:[_estimate secondsRemaining]];
    BTTaskPicture *last = [[_picture retain] autorelease];
    BTTaskPicture *picture = [self pictureWithStatus:status fraction:fraction];
    if ([picture isEqual:last]) {
        return nil;
    }
    _pictureTime = now;
    return picture;
}

@end
