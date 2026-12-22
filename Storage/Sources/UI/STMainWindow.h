/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The name Storage's window keeps its frame under in the defaults. */
extern NSString *const STMainWindowAutosaveName;

/* Storage's window: titled, resizable, centered, at the size it was left
 * and never smaller than its minimum content size, at any scale. */
NSWindow *STNewMainWindow(void);
