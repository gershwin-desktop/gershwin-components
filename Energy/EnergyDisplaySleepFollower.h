/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* Turns the screen off and on when powerd says so.  powerd does not blank
 * the screen itself: it posts com.apple.iokit.hid.displayStatus with
 * notify(3), 0 once the display should be off and 1 while it should be on,
 * and leaves the switching to whoever owns the display.  This is that
 * owner's side for an X session.  X's own DPMS timers are set to zero so
 * powerd's displaysleep is the only timer, as the Energy pane shows it.
 *
 * powerd's state is read by the gershwin-display-status helper, since
 * notify(3) may not be used inside a GNUstep process on NextBSD (see
 * display-status.c).  Meant to run for the whole session in one process
 * that is always there (Menu); it lives in libEnergyBackend next to the
 * timer it follows. */
@interface EnergyDisplaySleepFollower : NSObject

+ (instancetype)sharedFollower;

/* Starts following; NO, with the reason logged, where the helper is not
 * installed (any system but NextBSD) or there is no xset to switch the
 * display with. */
- (BOOL)start;

@end
