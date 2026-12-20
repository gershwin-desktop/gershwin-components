/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Between the library's own classes; nothing outside libStatusBar sees
 * these. */

#import "StatusBarHost.h"

@class SBStatusBar;

/* The bar of the session: +[NSStatusBar systemStatusBar] answers with
   the one instance. */
@interface SBStatusBar : NSStatusBar
- (NSArray *)items;
- (void)itemChanged:(NSStatusItem *)item;
@end

/* An item of the bar; the toolkit's placeholder has no state of its own
   worth keeping, so every member is answered here. */
@interface SBStatusItem : NSStatusItem
- (instancetype)initWithBar:(SBStatusBar *)bar length:(CGFloat)length
              automaticName:(NSString *)name;
/* Taken off its bar: it changes nothing on any bar from now on. */
- (void)detach;
- (void)buttonChanged;
- (void)save;
- (NSInteger)actionMask;
/* What the person or program chose, not counting a hiding for the session. */
- (BOOL)isShown;
- (void)hideForSession:(BOOL)hidden;
@end

/* The item's button: every change of how it looks is the item's change. */
@interface SBStatusBarButton : NSStatusBarButton
@property (nonatomic, weak) SBStatusItem *item;
@end
