/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What the Windows pane keeps for the window manager.  The window manager
   reads its settings from the "WindowManager" defaults domain; this class
   only turns that domain's dictionary into answers and back, so it can be
   tested without touching anybody's defaults. */

extern NSString * const WindowsPreferencesDomain;
extern NSString * const WindowsPreferencesSnapKey;
extern NSString * const WindowsPreferencesSnapChangedNotification;

@interface WindowsPreferences : NSObject

/* Dragging to a screen edge snaps unless the key says NO (also when absent,
   as in the window manager). */
+ (BOOL)snapEnabledInSettings:(NSDictionary *)settings;

/* A copy of the settings with the snap key set; other keys stay. */
+ (NSDictionary *)settings:(NSDictionary *)settings withSnapEnabled:(BOOL)enabled;

/* The stored domain of the window manager, and writing it back. */
+ (NSDictionary *)storedSettings;
+ (void)storeSettings:(NSDictionary *)settings;

/* Tells the running window manager the new value at once; it listens for
   this instead of re-reading its defaults file. */
+ (void)announceSnapEnabled:(BOOL)enabled;

@end
