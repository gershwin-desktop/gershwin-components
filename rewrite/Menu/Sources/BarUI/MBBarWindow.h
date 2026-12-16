/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The bar's window.  Only the bar controller places it: the toolkit's own
   move of every window by its monitor's shift on a screen change would move
   it a second time, often onto another monitor (Q074). */
@interface MBBarWindow : NSWindow
@end

/* The bar's one view, its window's content view: it paints the theme's
   horizontal menu background and the rounded top corners over its whole
   bounds in one pass, so no partial repaint can lay the translucent
   gradient over earlier pixels (Q095, Q096), and it takes every hit of its
   bounds, so no view above it swallows a click (Q098). */
@interface MBBarView : NSView
@end
