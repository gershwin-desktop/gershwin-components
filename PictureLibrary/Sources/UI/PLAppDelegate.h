/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLAppDelegate_h
#define PLAppDelegate_h

#import <AppKit/AppKit.h>

/**
 * Opens the library (the folder, its database and the writer that
 * keeps it), builds the menus and the window, and writes what is left
 * when quitting.
 */
@interface PLAppDelegate : NSObject <NSApplicationDelegate>
@end

#endif /* PLAppDelegate_h */
