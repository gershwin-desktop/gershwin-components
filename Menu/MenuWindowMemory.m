/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuWindowMemory.h"

@implementation MenuWindowMemory
{
    /* Window number to the time it was remembered. */
    NSMutableDictionary<NSNumber *, NSNumber *> *_since;
    NSUInteger _capacity;
}

- (instancetype)initWithLifetime:(NSTimeInterval)lifetime capacity:(NSUInteger)capacity
{
    self = [super init];
    if (self) {
        _lifetime = lifetime;
        _capacity = MAX(capacity, (NSUInteger)1);
        _since = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSUInteger)count
{
    return [_since count];
}

- (void)rememberWindow:(unsigned long)window at:(NSTimeInterval)now
{
    NSNumber *key = @(window);
    if ([_since objectForKey:key] == nil && [_since count] >= _capacity) {
        NSNumber *oldestKey = nil;
        double oldest = 0;
        for (NSNumber *k in _since) {
            double t = [[_since objectForKey:k] doubleValue];
            if (oldestKey == nil || t < oldest) {
                oldest = t;
                oldestKey = k;
            }
        }
        [_since removeObjectForKey:oldestKey];
    }
    [_since setObject:@(now) forKey:key];
}

- (BOOL)remembersWindow:(unsigned long)window at:(NSTimeInterval)now
{
    NSNumber *key = @(window);
    NSNumber *since = [_since objectForKey:key];
    if (since == nil) {
        return NO;
    }
    if (now - [since doubleValue] < _lifetime) {
        return YES;
    }
    [_since removeObjectForKey:key];
    return NO;
}

- (void)forgetWindow:(unsigned long)window
{
    [_since removeObjectForKey:@(window)];
}

- (void)forgetExpiredAt:(NSTimeInterval)now
{
    NSMutableArray *expired = [NSMutableArray array];
    for (NSNumber *k in _since) {
        if (now - [[_since objectForKey:k] doubleValue] >= _lifetime) {
            [expired addObject:k];
        }
    }
    [_since removeObjectsForKeys:expired];
}

@end
