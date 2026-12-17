/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The search box under the menu bar: its window, and what it holds while
   the user types. */

/* The text of field in window as the user sees it.  While the field is
   being edited the field editor holds what was typed; the field's own value
   is brought up to date only when editing ends, so it lags behind by the
   last key. */
NSString *ActionSearchFieldText(NSWindow *window, NSTextField *field);

/* A window of windowClass for the box: borderless, at status level, hidden
   only when the search closes it, and typed as a dock window.  The window
   manager restacks a program's dock windows before the popups of a dock's
   program, so the results list stays above the box; it reads the type
   when the window is mapped, so the X window is made at once and kept
   between showings, which keep the type. */
NSWindow *ActionSearchMakeBoxWindow(Class windowClass, NSRect contentRect);
