/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/*
 * Tells when another program lays a menu bar of its own over this one, so
 * that this one can get out of its way.  That program names a window of its
 * own in the root window's _GERSHWIN_MENU_BAR_COVERED property, and deletes
 * the property when its bar is gone.  The window being destroyed counts the
 * same, so that a program that crashed does not leave the screen without a
 * menu bar.
 */
@interface MenuBarCover : NSObject <RunLoopEvents>
/* "handler" is called on every change, and at once if already covered.  The
   watching lasts as long as the object. */
- (instancetype) initWithHandler: (void (^)(BOOL covered))handler;
@end
