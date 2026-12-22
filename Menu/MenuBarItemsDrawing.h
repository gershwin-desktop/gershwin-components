/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Draws the items of a horizontal menu view in the bar where they meet
   dirtyRect, and no background: the bar's background view paints that
   once for the whole bar.  NSMenuView's own drawing would have the theme
   paint a menu background over the view's frame as well, a second pass
   that shows as a strip of another shade wherever it differs from the
   bar's. */
void MenuBarDrawItems(NSMenuView *view, NSRect dirtyRect);
