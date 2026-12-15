/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWProgressEstimate.h"

/* A rate measured over less than this is mostly one file's compile time. */
static const NSTimeInterval BWEstimateSampleInterval = 0.5;
/* Before this much time has passed no estimate is worth showing. */
static const NSTimeInterval BWEstimateWarmUp = 2.0;
/* Weight of the newest sample in the smoothed rate. */
static const double BWEstimateSmoothing = 0.3;

/* Where the wording of the remaining time switches to the next coarser
 * unit: each bound sits halfway to the next round value, so a figure is
 * rounded before it is named. */
static const NSTimeInterval BWSecondsStep = 5.0;
static const NSTimeInterval BWSecondsLimit = 55.0;
static const NSTimeInterval BWOneMinuteLimit = 90.0;
static const NSTimeInterval BWMinutesLimit = 3570.0;
static const NSTimeInterval BWOneHourLimit = 5400.0;
static const NSTimeInterval BWSecondsPerMinute = 60.0;
static const NSTimeInterval BWSecondsPerHour = 3600.0;

@implementation BWProgressEstimate
{
    NSTimeInterval _start;
    NSTimeInterval _sampleTime;
    double _sampleDone;
    double _rate;
}

- (instancetype)initWithTotal:(double)total startTime:(NSTimeInterval)start
{
    self = [super init];
    if (self) {
        [self setTotal:total];
        _start = start;
        _sampleTime = start;
    }
    return self;
}

- (void)setTotal:(double)total
{
    _total = (total > 0.0) ? total : 0.0;
}

- (void)setDone:(double)done atTime:(NSTimeInterval)now
{
    if (done <= _done) {
        return;
    }
    _done = (done < _total) ? done : _total;

    NSTimeInterval span = now - _sampleTime;
    if (span < BWEstimateSampleInterval) {
        return;
    }
    double rate = (_done - _sampleDone) / span;
    _rate = (_rate > 0.0) ? (_rate + BWEstimateSmoothing * (rate - _rate)) : rate;
    _sampleTime = now;
    _sampleDone = _done;
}

- (NSTimeInterval)secondsRemaining
{
    if (_rate <= 0.0 || (_sampleTime - _start) < BWEstimateWarmUp) {
        return -1.0;
    }
    return (_total - _done) / _rate;
}

+ (NSString *)descriptionOfSecondsRemaining:(NSTimeInterval)seconds
{
    unsigned long n;

    if (seconds < 0.0) {
        return nil;
    }
    if (seconds < BWSecondsLimit) {
        /* Seconds in steps of five: a count that changes every second
         * promises a precision the estimate does not have. */
        n = (unsigned long)(BWSecondsStep * ceil(seconds / BWSecondsStep));
        if (n < (unsigned long)BWSecondsStep) {
            n = (unsigned long)BWSecondsStep;
        }
        return [NSString stringWithFormat:NSLocalizedString(@"About %lu seconds", @"Time left"), n];
    }
    if (seconds < BWOneMinuteLimit) {
        return NSLocalizedString(@"About a minute", @"Time left");
    }
    if (seconds < BWMinutesLimit) {
        n = (unsigned long)floor((seconds / BWSecondsPerMinute) + 0.5);
        return [NSString stringWithFormat:NSLocalizedString(@"About %lu minutes", @"Time left"), n];
    }
    if (seconds < BWOneHourLimit) {
        return NSLocalizedString(@"About an hour", @"Time left");
    }
    n = (unsigned long)floor((seconds / BWSecondsPerHour) + 0.5);
    return [NSString stringWithFormat:NSLocalizedString(@"About %lu hours", @"Time left"), n];
}

+ (NSString *)descriptionOfFiles:(NSInteger)done
                         ofTotal:(NSInteger)total
                secondsRemaining:(NSTimeInterval)seconds
{
    NSString *amount = [NSString stringWithFormat:NSLocalizedString(@"%ld of %ld files",
                                                                    @"Files compiled of the total"),
                                                  (long)done, (long)total];
    NSString *time = [self descriptionOfSecondsRemaining:seconds];

    if (time == nil) {
        return amount;
    }
    return [NSString stringWithFormat:@"%@ - %@", amount, time];
}

@end
