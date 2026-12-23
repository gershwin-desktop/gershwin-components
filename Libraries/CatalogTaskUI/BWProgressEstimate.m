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

/* Units as the file manager counts them. */
static const double BWBytesPerKilobyte = 1000.0;
static const double BWBytesPerMegabyte = 1000000.0;
static const double BWBytesPerGigabyte = 1000000000.0;

/* The bytes in the unit that suits the scale, rounded down: nothing is
 * complete before it is. */
static NSString *amountInUnitOf(long long bytes, long long scale)
{
    double unit = BWBytesPerKilobyte;
    NSString *format = NSLocalizedString(@"%@ kB", @"Amount in kilobytes");
    if (scale >= BWBytesPerGigabyte) {
        unit = BWBytesPerGigabyte;
        format = NSLocalizedString(@"%@ GB", @"Amount in gigabytes");
    } else if (scale >= BWBytesPerMegabyte) {
        unit = BWBytesPerMegabyte;
        format = NSLocalizedString(@"%@ MB", @"Amount in megabytes");
    }
    /* One decimal while the figure would otherwise hardly move. */
    int decimals = (unit > BWBytesPerKilobyte && scale < 10.0 * unit) ? 1 : 0;
    double step = decimals == 1 ? 10.0 : 1.0;
    NSNumberFormatter *formatter = [[[NSNumberFormatter alloc] init] autorelease];
    [formatter setFormatterBehavior:NSNumberFormatterBehavior10_4];
    [formatter setNumberStyle:NSNumberFormatterDecimalStyle];
    [formatter setMinimumFractionDigits:decimals];
    [formatter setMaximumFractionDigits:decimals];
    double amount = floor((double)bytes / unit * step) / step;
    return [NSString stringWithFormat:format, [formatter stringFromNumber:[NSNumber numberWithDouble:amount]]];
}

static NSString *withTimeLeft(NSString *amount, NSString *time)
{
    return time == nil ? amount : [NSString stringWithFormat:@"%@ - %@", amount, time];
}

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
    return withTimeLeft(amount, [self descriptionOfSecondsRemaining:seconds]);
}

+ (NSString *)descriptionOfBytes:(long long)done
                         ofTotal:(long long)total
                secondsRemaining:(NSTimeInterval)seconds
{
    if (total <= 0) {
        return [NSString stringWithFormat:NSLocalizedString(@"%@ downloaded", @"Amount, the total is not known"),
                                          amountInUnitOf(done, done)];
    }
    NSString *amount = [NSString stringWithFormat:NSLocalizedString(@"%@ of %@ downloaded",
                                                                    @"Amount of the total amount"),
                                                  amountInUnitOf(done, total), amountInUnitOf(total, total)];
    return withTimeLeft(amount, [self descriptionOfSecondsRemaining:seconds]);
}

@end
