/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "GSMenuExtra.h"

/**
 * The desktop's notification server.  Programs that send a notification
 * over D-Bus (org.freedesktop.Notifications) have it shown as a translucent
 * panel at the top right of the screen; this extra's menu turns Do Not
 * Disturb on and off and lists what was shown lately.
 *
 * It is only built where libdbus is, because without it there is nothing
 * for a program to send a notification to.  When another notification
 * daemon already runs, this one leaves it alone, and says so in its menu.
 */
@interface NotificationsExtra : NSObject <GSMenuExtra>
@end
