/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

// How many watchdog ticks in a row the shown window has been found unmapped.
typedef struct {
    unsigned long windowId;
    NSUInteger unmappedTicks;
} MenuWatchdogState;

// Forgets the count, e.g. when the watchdog stops looking at the window.
void MenuWatchdogReset(MenuWatchdogState *state);

// Decides one watchdog tick for the shown window. A destroyed window is
// cleared at once; an unmapped one only when it was unmapped on the previous
// tick too, because some apps report windows unmapped while creating them.
BOOL MenuWatchdogShouldClear(MenuWatchdogState *state,
                             unsigned long windowId,
                             BOOL valid,
                             BOOL mapped);

// How much of the shown window a watchdog tick checks.
typedef NS_ENUM(NSInteger, MenuWatchdogInspection) {
    MenuWatchdogInspectNothing,     // no menu shown, or another window is active
    MenuWatchdogInspectExistence,   // only whether the window still exists
    MenuWatchdogInspectExistenceAndMapping,
};

// Decides what a watchdog tick checks. The shown window that is active and
// has its menu is checked only for existence: a window manager may keep
// reporting a window as active after its app died, while a minimized but
// active window keeps its menu. With no active window (reported both while
// an app juggles helper windows and after the frontmost app died) and for a
// shown window without a menu, mapping is checked too.
MenuWatchdogInspection MenuWatchdogInspectionFor(unsigned long activeWindow,
                                                 unsigned long shownWindow,
                                                 BOOL shownHasMenu);
