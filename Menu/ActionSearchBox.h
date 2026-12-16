/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The search box under the menu bar: what it holds while the user types. */

/* The text of field in window as the user sees it.  While the field is
   being edited the field editor holds what was typed; the field's own value
   is brought up to date only when editing ends, so it lags behind by the
   last key. */
NSString *ActionSearchFieldText(NSWindow *window, NSTextField *field);
