/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Posted when the left button goes down on the bar, before the press is
   handled (a menu opens and is tracked from it, Q444). */
extern NSString *const MBBarPressNotification;

/* The bar's window.  Only the bar controller places it: the toolkit's own
   move of every window by its monitor's shift on a screen change would move
   it a second time, often onto another monitor (Q074). */
@interface MBBarWindow : NSWindow
@end

/* The bar's opaque view, its window's content view: every repaint, also
   one its titles (MBBarMenuView) ask for, starts here and covers its whole
   bounds: the theme's horizontal menu background, then the titles, then
   the rounded top corners, so no partial repaint can lay the translucent
   gradient over earlier pixels (Q095, Q096).  The titles and, at the
   right end, the status items are its only subviews, side by side, so no
   other view swallows a click (Q098). */
@interface MBBarView : NSView
@end
