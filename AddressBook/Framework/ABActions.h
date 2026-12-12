/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * An action plug-in adds a command to the menu of a value on a card (an
 * email address, a phone number). It is a bundle in Library/Address Book
 * Plug-Ins whose principal class answers these messages.
 */

#import <Foundation/Foundation.h>

@class ABPerson;

@interface NSObject (ABActionDelegate)
/* The property whose values the action is for, kABEmailProperty for instance */
- (NSString *)actionProperty;
/* The menu item's title for the value identifier of person */
- (NSString *)titleForPerson:(ABPerson *)person identifier:(NSString *)identifier;
- (void)performActionForPerson:(ABPerson *)person identifier:(NSString *)identifier;
/* Optional: whether the item can be chosen */
- (BOOL)shouldEnableActionForPerson:(ABPerson *)person identifier:(NSString *)identifier;
@end
