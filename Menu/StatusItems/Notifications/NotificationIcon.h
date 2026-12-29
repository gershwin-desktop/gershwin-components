/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class GWNotification;

/** Finds the picture a notification should carry: what the sender put in it,
    and failing that the icon of the program that sent it. */
@interface GWNotificationIcon : NSObject

/** In order: the image-data hint, the image-path hint, the app_icon argument
    (a path, a file URL or an icon theme name), the icon named by the sender's
    desktop file, and the icon of an application of the sender's name.  nil
    when none of them leads anywhere. */
+ (NSImage *)iconForNotification:(GWNotification *)notification;

/** The file for an icon theme name, looked for under each root in
    <root>/hicolor/<size>/apps/ from the largest size down, then in
    <root>/../pixmaps; a name that is already a file is returned as it is. */
+ (NSString *)pathForIconNamed:(NSString *)name inRoots:(NSArray<NSString *> *)roots;

/** The Icon= value of a desktop file's [Desktop Entry] group. */
+ (NSString *)iconNameInDesktopFileContents:(NSString *)contents;

@end
