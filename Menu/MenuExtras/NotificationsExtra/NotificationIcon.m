/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationIcon.h"

#import "NotificationCenter.h"

@implementation GWNotificationIcon

+ (NSArray<NSString *> *)iconRoots
{
    NSString *home = NSHomeDirectory();
    return @[ [home stringByAppendingPathComponent:@".local/share/icons"],
              @"/usr/local/share/icons", @"/usr/share/icons" ];
}

+ (NSArray<NSString *> *)applicationRoots
{
    NSString *home = NSHomeDirectory();
    return @[ [home stringByAppendingPathComponent:@".local/share/applications"],
              @"/usr/local/share/applications", @"/usr/share/applications" ];
}

+ (NSString *)pathForIconNamed:(NSString *)name inRoots:(NSArray<NSString *> *)roots
{
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([name hasPrefix:@"/"]) {
        return [fm fileExistsAtPath:name] ? name : nil;
    }
    /* Bitmaps only: the drawing code cannot read a vector file.  Largest
       first, so that the icon is never scaled up. */
    NSArray *sizes = @[ @"512x512", @"256x256", @"128x128", @"96x96", @"64x64", @"48x48", @"32x32" ];
    for (NSString *root in roots) {
        for (NSString *size in sizes) {
            NSString *path = [NSString stringWithFormat:@"%@/hicolor/%@/apps/%@.png", root, size, name];
            if ([fm fileExistsAtPath:path]) {
                return path;
            }
        }
        NSString *pixmap = [NSString stringWithFormat:@"%@/../pixmaps/%@.png", root, name];
        if ([fm fileExistsAtPath:pixmap]) {
            return [pixmap stringByStandardizingPath];
        }
    }
    return nil;
}

+ (NSString *)iconNameInDesktopFileContents:(NSString *)contents
{
    BOOL inEntry = NO;
    for (NSString *line in [contents componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"["]) {
            inEntry = [line hasPrefix:@"[Desktop Entry]"];
        } else if (inEntry && [line hasPrefix:@"Icon="]) {
            return [line substringFromIndex:5];
        }
    }
    return nil;
}

+ (NSImage *)imageFromHint:(NSDictionary *)hint
{
    NSInteger width = [[hint objectForKey:@"width"] integerValue];
    NSInteger height = [[hint objectForKey:@"height"] integerValue];
    NSInteger rowstride = [[hint objectForKey:@"rowstride"] integerValue];
    NSInteger channels = [[hint objectForKey:@"channels"] integerValue];
    BOOL alpha = [[hint objectForKey:@"hasAlpha"] boolValue];
    NSData *data = [hint objectForKey:@"data"];

    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:width
                                                                    pixelsHigh:height
                                                                 bitsPerSample:8
                                                               samplesPerPixel:channels
                                                                      hasAlpha:alpha
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    if (rep == nil) {
        return nil;
    }
    /* The wire rows are rowstride apart and the bitmap's are its own
       bytesPerRow apart, so the pixels are copied row by row. */
    for (NSInteger y = 0; y < height; y++) {
        memcpy([rep bitmapData] + y * [rep bytesPerRow],
               (const unsigned char *)[data bytes] + y * rowstride, width * channels);
    }
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
    [image addRepresentation:rep];
    return image;
}

+ (NSImage *)imageNamed:(NSString *)name
{
    if ([name length] == 0) {
        return nil;
    }
    if ([name hasPrefix:@"file://"]) {
        name = [[NSURL URLWithString:name] path];
    }
    NSString *path = [self pathForIconNamed:name inRoots:[self iconRoots]];
    if (path == nil) {
        path = [self pathForIconNamed:name inRoots:@[ @"/usr/share/icons" ]];
    }
    if (path != nil) {
        return [[NSImage alloc] initWithContentsOfFile:path];
    }
    return [NSImage imageNamed:name];
}

+ (NSImage *)iconOfDesktopEntry:(NSString *)entry
{
    if ([entry length] == 0) {
        return nil;
    }
    NSString *file = [entry hasSuffix:@".desktop"] ? entry : [entry stringByAppendingString:@".desktop"];
    for (NSString *root in [self applicationRoots]) {
        NSString *contents = [NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:file]
                                                       encoding:NSUTF8StringEncoding
                                                          error:NULL];
        if (contents != nil) {
            return [self imageNamed:[self iconNameInDesktopFileContents:contents]];
        }
    }
    return nil;
}

+ (NSImage *)iconForNotification:(GWNotification *)notification
{
    NSImage *image = nil;
    if ([notification imageData] != nil) {
        image = [self imageFromHint:[notification imageData]];
    }
    if (image == nil) {
        image = [self imageNamed:[notification imagePath]];
    }
    if (image == nil) {
        image = [self imageNamed:[notification appIcon]];
    }
    if (image == nil) {
        image = [self iconOfDesktopEntry:[notification desktopEntry]];
    }
    if (image == nil && [[notification appName] length] > 0) {
        /* A Gershwin application is found by its name, and its bundle
           knows its icon. */
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        NSString *path = [workspace fullPathForApplication:[notification appName]];
        if (path != nil) {
            image = [workspace iconForFile:path];
        }
    }
    return image;
}

@end
