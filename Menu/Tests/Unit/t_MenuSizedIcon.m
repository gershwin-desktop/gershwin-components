/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The pictures of the menu entries (Q073, Q443): a big icon becomes a
   36 pixel image with pixels in it, averaged by hand; a small one, one that
   is no bitmap and nil stay as they are; the picture of an image file is
   read once and kept per path.  Headless. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBMenuIcon.h"

/* A square bitmap, red where x < half of the width and fully opaque, with
   a transparent right half. */
static NSImage *Icon(NSInteger side, BOOL grey, BOOL wide)
{
    NSInteger samples = grey ? 2 : 4;
    NSInteger bits = wide ? 16 : 8;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:side pixelsHigh:side bitsPerSample:bits
                 samplesPerPixel:samples hasAlpha:YES isPlanar:NO
                  colorSpaceName:grey ? NSCalibratedWhiteColorSpace : NSDeviceRGBColorSpace
                     bytesPerRow:0 bitsPerPixel:0] autorelease];
    unsigned char *data = [rep bitmapData];
    NSInteger row = [rep bytesPerRow];
    for (NSInteger y = 0; y < side; y++) {
        for (NSInteger x = 0; x < side; x++) {
            BOOL left = x < side / 2;
            unsigned char *pixel = data + y * row + x * samples * (bits / 8);
            for (NSInteger i = 0; i < samples * (bits / 8); i++) {
                pixel[i] = 0;
            }
            /* The first byte of a 16 bit sample is its low one here (little
               endian), the second the high one the reader keeps. */
            NSInteger step = bits / 8;
            if (left) {
                pixel[step - 1] = 255;
                pixel[(samples - 1) * step + step - 1] = 255;
            }
        }
    }
    NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(side, side)] autorelease];
    [image addRepresentation:rep];
    return image;
}

static NSBitmapImageRep *Bitmap(NSImage *image)
{
    for (NSImageRep *rep in [image representations]) {
        if ([rep isKindOfClass:[NSBitmapImageRep class]]) {
            return (NSBitmapImageRep *)rep;
        }
    }
    return nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    START_SET("scaling")
        NSImage *big = Icon(512, NO, NO);
        NSImage *small = MBMenuSizedIcon(big);
        NSBitmapImageRep *rep = Bitmap(small);
        PASS(small != big && rep != nil, "a 512 pixel icon becomes another image");
        PASS([rep pixelsWide] == 36 && [rep pixelsHigh] == 36, "of 36 by 36 pixels");
        PASS(NSEqualSizes([small size], NSMakeSize(36, 36)), "drawn 36 points wide");
        const unsigned char *data = [rep bitmapData];
        NSInteger row = [rep bytesPerRow];
        const unsigned char *left = data + 10 * row + 4 * 4;
        const unsigned char *right = data + 10 * row + 30 * 4;
        PASS(left[0] == 255 && left[3] == 255, "the opaque side keeps its colour and alpha");
        PASS(right[3] == 0, "the transparent side stays transparent");
        PASS([rep bitmapData] != NULL, "the pixels are there, not an empty image");

        NSBitmapImageRep *grey = Bitmap(MBMenuSizedIcon(Icon(256, YES, NO)));
        PASS(grey != nil && [grey pixelsWide] == 36
             && ((const unsigned char *)[grey bitmapData] + 10 * [grey bytesPerRow] + 16)[0] == 255,
             "a grey icon with alpha is read too");
        NSBitmapImageRep *wide = Bitmap(MBMenuSizedIcon(Icon(256, NO, YES)));
        PASS(wide != nil && [wide pixelsWide] == 36
             && ((const unsigned char *)[wide bitmapData] + 10 * [wide bytesPerRow] + 16)[0] == 255,
             "and one of two bytes per sample");
    END_SET("scaling")

    START_SET("left as it is")
        NSImage *tiny = Icon(32, NO, NO);
        PASS(MBMenuSizedIcon(tiny) == tiny, "an icon of 36 pixels or less is handed back");
        PASS(MBMenuSizedIcon(nil) == nil, "nil stays nil");
        NSImage *empty = [[[NSImage alloc] initWithSize:NSMakeSize(100, 100)] autorelease];
        PASS(MBMenuSizedIcon(empty) == empty, "an image with no bitmap is handed back");
    END_SET("left as it is")

    START_SET("by path")
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"t_MenuSizedIcon-%d.png", getpid()]];
        NSData *png = [Bitmap(Icon(300, NO, NO)) representationUsingType:NSPNGFileType
                                                              properties:@{}];
        PASS([png writeToFile:path atomically:NO], "a 300 pixel PNG is written");
        NSImage *icon = MBMenuIcon(path, nil);
        PASS(icon != nil && [Bitmap(icon) pixelsWide] == 36, "an image file is read at 36 pixels");
        PASS(MBMenuIcon(path, nil) == icon, "and kept: the second call is the same image");
        PASS(MBMenuIcon(path, @"/nowhere") == icon, "the image file wins over the file");
        PASS(MBMenuIcon(nil, nil) == nil && MBMenuIcon(@"", @"") == nil, "no path, no picture");
        PASS(MBMenuIcon(@"/nowhere/icon.png", nil) == nil, "an unreadable image has none");
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    END_SET("by path")

    [pool release];
    return 0;
}
