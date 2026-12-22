/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTHangWatch.h"
#import "BTProcessList.h"
#import "BTWindowProcess.h"

static const NSTimeInterval lookEvery = 2.0;
static const NSTimeInterval askingAfter = 8.0;
static const double busyShare = 0.25;

@implementation BTHangWatch

- (id)initWithPrefixDirectory:(NSString *)directory
{
    self = [super init];
    if (self != nil) {
        _directory = [directory copy];
        _quietSince = [[NSDate alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_directory release];
    [_last release];
    [_lastLook release];
    [_quietSince release];
    [_askingSince release];
    [super dealloc];
}

- (BOOL)worksSince:(NSDictionary *)last now:(NSDictionary *)now after:(NSTimeInterval)seconds
{
    /* Also a program that started or ended is a sign of work. */
    if (last == nil || ![[NSSet setWithArray:[last allKeys]] isEqual:[NSSet setWithArray:[now allKeys]]]) {
        return YES;
    }
    double used = 0;
    for (NSNumber *process in now) {
        BTProcessWork *before = [last objectForKey:process];
        BTProcessWork *after = [now objectForKey:process];
        if ([after written] != [before written]) {
            return YES;
        }
        used += [after seconds] - [before seconds];
    }
    return used > busyShare * seconds;
}

- (void)look
{
    NSTimeInterval seconds = _lastLook == nil ? lookEvery : -[_lastLook timeIntervalSinceNow];
    if (seconds >= lookEvery) {
        NSDictionary *now = [BTProcessList workInPrefix:_directory];
        BOOL works = [self worksSince:_last now:now after:seconds];
        BOOL asks = !works && [BTProcessesWithWindows() intersectsSet:[NSSet setWithArray:[now allKeys]]];
        if (!asks) {
            [_askingSince release];
            _askingSince = nil;
        } else if (_askingSince == nil) {
            _askingSince = [[NSDate alloc] init];
        }
        /* The person may take any time to answer a question. */
        if (works || asks) {
            [_quietSince release];
            _quietSince = [[NSDate alloc] init];
        }
        [_last release];
        _last = [now retain];
        [_lastLook release];
        _lastLook = [[NSDate alloc] init];
    }
}

- (BOOL)isAsking
{
    [self look];
    return _askingSince != nil && -[_askingSince timeIntervalSinceNow] >= askingAfter;
}

- (NSTimeInterval)quietTime
{
    [self look];
    return -[_quietSince timeIntervalSinceNow];
}

@end
