/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STMainWindow.h"
#import "STAppearance.h"

NSString *const STMainWindowAutosaveName = @"StorageWindow";

NSWindow *STNewMainWindow(void)
{
    NSRect frame = NSMakeRect(0, 0, ST_WINDOW_WIDTH, ST_WINDOW_HEIGHT);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                             | NSMiniaturizableWindowMask | NSResizableWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    /* ARC owns the window; one that also released itself on closing
     * would be freed twice. */
    [window setReleasedWhenClosed:NO];
    /* Window frames, and with them -setMinSize:, are device pixels, so a
     * minimum in points has to go through the content size, which the
     * window scales: at a scale factor of 2 -setMinSize: let the window
     * shrink to half the size its contents need. */
    [window setContentMinSize:NSMakeSize(ST_WINDOW_MIN_WIDTH, ST_WINDOW_MIN_HEIGHT)];
    /* The kept frame is in the device pixels of the run that saved it and
     * says nothing of its scale (libs-gui's -stringWithSavedFrame), so a
     * frame kept at scale 1 comes back at half its size in points at
     * scale 2.  The minimum set above keeps such a frame large enough
     * for the window's contents. */
    [window setFrameAutosaveName:STMainWindowAutosaveName];
    [window center];
    return window;
}
