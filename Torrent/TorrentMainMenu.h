/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

/* Builds the menu bar with the same menus, order, labels and shortcuts as
 * Transmission-Qt, so the desktop's global menu shows what that program shows. */
@interface TorrentMainMenu : NSObject

+ (NSMenu *)mainMenuWithTarget: (id)target;
+ (NSMenu *)torrentMenuWithTarget: (id)target;
/* The menu of the notification area icon. */
+ (NSMenu *)trayMenuWithTarget: (id)target;

@end
