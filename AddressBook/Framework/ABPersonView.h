/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Shows a card, and lets the user edit it. Put it in a scroll view: it
 * grows as tall as the card needs. Each value's label opens a menu of what
 * can be done with it (send an email, open a page, copy), together with the
 * commands of the action plug-ins in Library/Address Book Plug-Ins.
 */

#import <AppKit/AppKit.h>

@class ABPerson;

@interface ABPersonView : NSView

@property (nonatomic, assign) BOOL editing;
@property (nonatomic, strong) ABPerson *person;
@property (nonatomic, assign) BOOL shouldShowLinkedPeople;

@end
