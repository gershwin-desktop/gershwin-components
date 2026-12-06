/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationCenter.h"

static const NSTimeInterval kDefaultExpiry = 5.0;

@implementation GWNotification

- (BOOL)hasDefaultAction
{
    NSArray *actions = [self actions];
    for (NSUInteger i = 0; i + 1 < [actions count]; i += 2) {
        if ([[actions objectAtIndex:i] isEqualToString:@"default"]) {
            return YES;
        }
    }
    return NO;
}

@end

@implementation GWNotificationCenter
{
    NSLock *_idLock;
    uint32_t _lastIdentifier;
    NSMutableArray<GWNotification *> *_visible;
    NSMutableArray<GWNotification *> *_waiting;
    NSMutableArray<GWNotification *> *_history;
}

- (instancetype)init
{
    self = [super init];
    if (self != nil) {
        _idLock = [[NSLock alloc] init];
        _visible = [[NSMutableArray alloc] init];
        _waiting = [[NSMutableArray alloc] init];
        _history = [[NSMutableArray alloc] init];
        _maxVisible = 5;
        _historyLimit = 20;
    }
    return self;
}

- (uint32_t)allocateIdentifierReplacing:(uint32_t)replacesId
{
    if (replacesId != 0) {
        return replacesId;
    }
    [_idLock lock];
    _lastIdentifier++;
    if (_lastIdentifier == 0) {
        _lastIdentifier = 1;
    }
    uint32_t identifier = _lastIdentifier;
    [_idLock unlock];
    return identifier;
}

+ (NSTimeInterval)expiryIntervalForNotification:(GWNotification *)notification
{
    if ([notification urgency] == GWNotificationUrgencyCritical) {
        return 0;
    }
    NSInteger timeout = [notification timeoutMs];
    if (timeout < 0) {
        return kDefaultExpiry;
    }
    return timeout / 1000.0;
}

- (NSTimeInterval)expiryIntervalForNotification:(GWNotification *)notification
{
    if (![self hidesAutomatically]) {
        return 0;
    }
    return [GWNotificationCenter expiryIntervalForNotification:notification];
}

- (NSArray<GWNotification *> *)visible
{
    return [_visible copy];
}

- (NSArray<GWNotification *> *)history
{
    return [_history copy];
}

- (void)clearHistory
{
    [_history removeAllObjects];
}

- (NSUInteger)indexOfIdentifier:(uint32_t)identifier inList:(NSArray<GWNotification *> *)list
{
    for (NSUInteger i = 0; i < [list count]; i++) {
        if ([[list objectAtIndex:i] identifier] == identifier) {
            return i;
        }
    }
    return NSNotFound;
}

- (void)recordInHistory:(GWNotification *)notification
{
    NSUInteger old = [self indexOfIdentifier:[notification identifier] inList:_history];
    if (old != NSNotFound) {
        [_history removeObjectAtIndex:old];
    }
    [_history insertObject:notification atIndex:0];
    while ([_history count] > _historyLimit) {
        [_history removeLastObject];
    }
}

- (void)post:(GWNotification *)notification
{
    if ([notification date] == nil) {
        [notification setDate:[NSDate date]];
    }
    [self recordInHistory:notification];

    if ([self doNotDisturb] && [notification urgency] != GWNotificationUrgencyCritical) {
        /* Told as closed at once: a client that waits for the user to
           act on it would otherwise wait for good. */
        [[self delegate] notificationCenter:self
                                   didClose:notification
                                     reason:GWNotificationClosedUndefined];
        return;
    }

    NSUInteger shown = [self indexOfIdentifier:[notification identifier] inList:_visible];
    if (shown != NSNotFound) {
        [_visible replaceObjectAtIndex:shown withObject:notification];
        [[self delegate] notificationCenter:self didShow:notification];
        return;
    }
    NSUInteger queued = [self indexOfIdentifier:[notification identifier] inList:_waiting];
    if (queued != NSNotFound) {
        [_waiting replaceObjectAtIndex:queued withObject:notification];
        return;
    }
    if ([_visible count] < [self maxVisible]) {
        [_visible addObject:notification];
        [[self delegate] notificationCenter:self didShow:notification];
    } else {
        [_waiting addObject:notification];
    }
}

- (BOOL)closeIdentifier:(uint32_t)identifier reason:(uint32_t)reason
{
    GWNotification *closed = nil;
    NSUInteger index = [self indexOfIdentifier:identifier inList:_visible];
    if (index != NSNotFound) {
        closed = [_visible objectAtIndex:index];
        [_visible removeObjectAtIndex:index];
    } else {
        index = [self indexOfIdentifier:identifier inList:_waiting];
        if (index == NSNotFound) {
            return NO;
        }
        closed = [_waiting objectAtIndex:index];
        [_waiting removeObjectAtIndex:index];
    }
    [[self delegate] notificationCenter:self didClose:closed reason:reason];

    while ([_waiting count] > 0 && [_visible count] < [self maxVisible]) {
        GWNotification *next = [_waiting objectAtIndex:0];
        [_waiting removeObjectAtIndex:0];
        [_visible addObject:next];
        [[self delegate] notificationCenter:self didShow:next];
    }
    return YES;
}

- (BOOL)invokeAction:(NSString *)actionKey identifier:(uint32_t)identifier
{
    NSUInteger index = [self indexOfIdentifier:identifier inList:_visible];
    if (index == NSNotFound) {
        return NO;
    }
    GWNotification *notification = [_visible objectAtIndex:index];
    [[self delegate] notificationCenter:self didInvokeAction:actionKey forNotification:notification];
    return [self closeIdentifier:identifier reason:GWNotificationClosedDismissed];
}

@end
