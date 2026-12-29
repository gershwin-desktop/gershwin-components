/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBDBusRegistry.h"

@interface MBDBusRegistration ()
@property (nonatomic, readwrite) unsigned long window;
@property (nonatomic, readwrite, copy) NSString *service;
@property (nonatomic, readwrite, copy) NSString *path;
@property (nonatomic, readwrite) NSUInteger generation;
@end

@implementation MBDBusRegistration

/* The program behind a registration: its unique name once known. */
- (BOOL)isFrom:(NSString *)sender
{
    return sender != nil
        && ([self.owner isEqualToString:sender]
            || (self.owner == nil && [self.service isEqualToString:sender]));
}

@end

@implementation MBDBusRegistry {
    NSMutableDictionary *_windows;
    NSUInteger _capacity;
    NSUInteger _generation;
}

- (instancetype)initWithCapacity:(NSUInteger)capacity
{
    if ((self = [super init])) {
        _windows = [NSMutableDictionary dictionary];
        _capacity = capacity > 0 ? capacity : 1;
    }
    return self;
}

- (instancetype)init
{
    return [self initWithCapacity:1024];
}

- (MBDBusRegistration *)registerWindow:(unsigned long)window service:(NSString *)service
                                  path:(NSString *)path owner:(NSString *)owner
                              replaced:(MBDBusRegistration **)replaced
{
    if (replaced != NULL) {
        *replaced = nil;
    }
    if (window == 0 || [service length] == 0 || [path length] == 0) {
        return nil;
    }
    MBDBusRegistration *old = _windows[@(window)];
    if (old == nil && [_windows count] >= _capacity) {
        MBDBusRegistration *oldest = nil;
        for (MBDBusRegistration *each in [_windows objectEnumerator]) {
            if (oldest == nil || each.generation < oldest.generation) {
                oldest = each;
            }
        }
        [_windows removeObjectForKey:@(oldest.window)];
    }
    MBDBusRegistration *registration = [[MBDBusRegistration alloc] init];
    registration.window = window;
    registration.service = service;
    registration.path = path;
    registration.owner = owner;
    registration.generation = ++_generation;
    registration.waiting = [NSMutableArray array];
    _windows[@(window)] = registration;
    if (replaced != NULL) {
        *replaced = old;
    }
    return registration;
}

- (MBDBusRegistration *)registrationForWindow:(unsigned long)window
{
    return _windows[@(window)];
}

- (BOOL)isCurrent:(MBDBusRegistration *)registration
{
    return registration != nil && _windows[@(registration.window)] == registration;
}

- (MBDBusRegistration *)unregisterWindow:(unsigned long)window sender:(NSString *)sender
{
    MBDBusRegistration *registration = _windows[@(window)];
    if (![registration isFrom:sender]) {
        return nil;
    }
    [_windows removeObjectForKey:@(window)];
    return registration;
}

- (MBDBusRegistration *)forgetWindow:(unsigned long)window
{
    MBDBusRegistration *registration = _windows[@(window)];
    [_windows removeObjectForKey:@(window)];
    return registration;
}

- (NSArray *)forgetOwner:(NSString *)owner
{
    NSMutableArray *gone = [NSMutableArray array];
    for (MBDBusRegistration *registration in [_windows allValues]) {
        if ([registration isFrom:owner]) {
            [gone addObject:registration];
            [_windows removeObjectForKey:@(registration.window)];
        }
    }
    return gone;
}

- (NSArray *)forgetAll
{
    NSArray *all = [_windows allValues];
    [_windows removeAllObjects];
    return all;
}

- (NSArray *)registrationsOfSender:(NSString *)sender path:(NSString *)path
{
    NSMutableArray *found = [NSMutableArray array];
    for (MBDBusRegistration *registration in [_windows objectEnumerator]) {
        if ([registration isFrom:sender] && [registration.path isEqualToString:path]) {
            [found addObject:registration];
        }
    }
    return found;
}

- (NSArray *)registrationsOfClient:(NSString *)client
{
    NSMutableArray *found = [NSMutableArray array];
    for (MBDBusRegistration *registration in [_windows objectEnumerator]) {
        if ([registration isFrom:client]) {
            [found addObject:registration];
        }
    }
    return found;
}

- (NSArray *)registrationsWaitingForName:(NSString *)name
{
    NSMutableArray *found = [NSMutableArray array];
    for (MBDBusRegistration *registration in [_windows objectEnumerator]) {
        if (registration.layout == nil && [registration.service isEqualToString:name]) {
            [found addObject:registration];
        }
    }
    return found;
}

@end
