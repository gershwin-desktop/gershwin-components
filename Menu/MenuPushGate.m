/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuPushGate.h"
#import <time.h>

/* Sources are forgotten once quiet for this long, when many are kept. */
static const NSTimeInterval MenuPushGateForgetAfter = 60.0;
static const NSUInteger MenuPushGateManySources = 128;
/* A push offered again comes this much after the interval, so it is not
   still inside it. */
static const NSTimeInterval MenuPushGateMargin = 0.01;

@interface MenuPushSource : NSObject
{
@public
    NSTimeInterval lastApplied;
    BOOL applied;
    NSUInteger latestTicket;
}
@end

@implementation MenuPushSource
@end

@implementation MenuPushGate
{
    NSMutableDictionary *_sources;
    NSUInteger _tickets;
}

- (instancetype)initWithInterval:(NSTimeInterval)interval
{
    self = [super init];
    if (self) {
        _interval = interval;
        _sources = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSUInteger)sourceCount
{
    @synchronized(self) {
        return [_sources count];
    }
}

- (void)forgetQuietSourcesAt:(NSTimeInterval)now
{
    if ([_sources count] < MenuPushGateManySources) {
        return;
    }
    NSMutableArray *quiet = [NSMutableArray array];
    for (id key in _sources) {
        MenuPushSource *s = [_sources objectForKey:key];
        if (now - s->lastApplied > MenuPushGateForgetAfter) {
            [quiet addObject:key];
        }
    }
    [_sources removeObjectsForKeys:quiet];
}

- (MenuPushVerdict)offerPushFrom:(id<NSCopying>)source
                              at:(NSTimeInterval)now
                          ticket:(NSUInteger *)ticket
                           delay:(NSTimeInterval *)delay
{
    @synchronized(self) {
        MenuPushSource *s = [_sources objectForKey:source];
        if (s == nil) {
            [self forgetQuietSourcesAt:now];
            s = [[MenuPushSource alloc] init];
            [_sources setObject:s forKey:source];
        }
        s->latestTicket = ++_tickets;
        if (ticket) {
            *ticket = s->latestTicket;
        }
        NSTimeInterval since = now - s->lastApplied;
        if (!s->applied || since >= _interval || since < 0) {
            s->applied = YES;
            s->lastApplied = now;
            return MenuPushApplyNow;
        }
        if (delay) {
            *delay = _interval - since + MenuPushGateMargin;
        }
        return MenuPushApplyLater;
    }
}

- (BOOL)ticket:(NSUInteger)ticket isLatestFrom:(id<NSCopying>)source
{
    @synchronized(self) {
        MenuPushSource *s = [_sources objectForKey:source];
        return s != nil && s->latestTicket == ticket;
    }
}

@end

NSTimeInterval MenuPushGateNow(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (NSTimeInterval)now.tv_sec + (NSTimeInterval)now.tv_nsec / 1e9;
}
