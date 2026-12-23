/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * The menus of one window as the helper wrote them down, for Menu: the
 * dictionaries of GNUStepMenuIPC.h, and the way back from an item chosen
 * there.  The text comes out of a foreign program and is believed nothing.
 */
@interface BTMenuAnswer : NSObject
{
    NSArray *_items;
}

/**
 * One line for each item, "depth flags mark title" (MenuShared.h).  Nil when
 * the lines are no menu.
 */
+ (BTMenuAnswer *)answerWithLines:(NSArray *)lines;

/** NO when there is nothing a person could choose. */
- (BOOL)isUsable;

/** YES when only states differ: what is dimmed or has a check mark. */
- (BOOL)hasSameItemsAs:(BTMenuAnswer *)other;

/**
 * [title, enabled, state] of each item, for a reader that finds items by
 * title.  Titles whose items differ in their state are left out, as they
 * would get the state of another item.
 */
- (NSArray *)statesEnabled:(BOOL)enabled;

/** With everything dimmed when the window takes no input. */
- (NSDictionary *)menuDataEnabled:(BOOL)enabled;

/**
 * "mark position position ...", for the helper, from the path of an item in
 * menuData.  Nil when the path leads to nothing that can be chosen.
 */
- (NSString *)commandForPath:(NSArray *)path;

@end
