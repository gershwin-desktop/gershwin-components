/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The part of the pane that has something in it, counted from its bottom
 * left corner.  Panes are built to all sorts of sizes with uneven margins. */
NSRect SPUsedRect(NSView *pane);
