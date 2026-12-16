/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Prints what the running Menu's inspector answers, for the A/B scripts:
 *
 *   menu-inspect snapshot          what the bar shows now, as JSON
 *   menu-inspect events [INDEX]    the events since INDEX (default 0), JSON
 *   menu-inspect now               this machine's monotonic milliseconds,
 *                                  the clock the events carry
 *   menu-inspect tree              the shown state and the menu tree only,
 *                                  in a form two runs can be compared in
 *   menu-inspect outline           the menu titles, one per line, indented by
 *                                  level, without the system menu
 *   menu-inspect grab FILE         the bar's own part of the screen (left
 *                                  edge to the status items) as a binary PPM
 *   menu-inspect same A B          exit 0 when two tree files or two PPM
 *                                  files are equal, else print the first
 *                                  difference and exit 1
 *
 * Talks to the inspector of the Menu on $DISPLAY (Menu started with
 * -MenuInspectorEnabled YES).  Exits 2 when no inspector answers or a file
 * cannot be read or written. */

#import <Foundation/Foundation.h>

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

@protocol MenuInspecting
- (bycopy NSDictionary *)snapshot;
- (bycopy NSDictionary *)eventsSince:(unsigned long)index;
@end

static NSString *ServiceName(void)
{
    NSMutableString *name =
        [NSMutableString stringWithString:@"io.github.gershwin-desktop.MenuInspector"];
    const char *display = getenv("DISPLAY");
    if (display != NULL) {
        NSMutableString *suffix = [NSMutableString string];
        for (const char *c = display; *c != '\0'; c++) {
            if (isalnum((unsigned char)*c)) {
                [suffix appendFormat:@"%c", *c];
            }
        }
        if ([suffix length] > 0) {
            [name appendFormat:@".%@", suffix];
        }
    }
    return name;
}

static int PrintJSON(id object)
{
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:&error];
    if (data == nil) {
        fprintf(stderr, "menu-inspect: %s\n", [[error description] UTF8String]);
        return 1;
    }
    fwrite([data bytes], 1, [data length], stdout);
    fputc('\n', stdout);
    return 0;
}

/* The comparable form of a snapshot: what is shown and the menu tree.
 * Times, the process id, the window id, the implementation name and the
 * status items (their titles change by themselves) are left out.  The
 * window id is kept only as "has a window", because ids differ from run
 * to run.  Keys are sorted so two runs print the same bytes. */
static NSDictionary *ComparableTree(NSDictionary *snapshot)
{
    NSMutableDictionary *tree = [NSMutableDictionary dictionary];
    for (NSString *key in @[ @"shows", @"applicationName", @"menu" ]) {
        id value = snapshot[key];
        if (value != nil) {
            tree[key] = value;
        }
    }
    tree[@"hasWindow"] = @([snapshot[@"window"] unsignedLongValue] != 0);
    return tree;
}

/* The titles of the menu tree, one per line, two spaces of indent per level,
 * separators as "-", disabled items with " (disabled)".  The system menu
 * (the first item) is left out: it is long and the same in every run.  The
 * scripts read it with grep and awk where the JSON of "tree" is awkward. */
static void PrintOutline(NSArray *items, int level, BOOL skipFirst)
{
    BOOL first = YES;
    for (NSDictionary *item in items) {
        if (first && skipFirst) {
            first = NO;
            continue;
        }
        first = NO;
        if ([item[@"separator"] boolValue]) {
            printf("%*s-\n", level * 2, "");
            continue;
        }
        BOOL disabled = item[@"enabled"] != nil && ![item[@"enabled"] boolValue];
        printf("%*s%s%s\n", level * 2, "", [(item[@"title"] ?: @"") UTF8String],
               disabled ? " (disabled)" : "");
        PrintOutline(item[@"submenu"][@"items"], level + 1, NO);
    }
}

/* The bar's part of the screen that the status items do not touch.  The
 * bar frame and the item widths come from the inspector; X coordinates
 * grow downwards, the bar frame's origin is at the bottom. */
static int Grab(NSDictionary *snapshot, const char *path)
{
    NSArray *frame = snapshot[@"barFrame"];
    if ([frame count] < 4) {
        fprintf(stderr, "menu-inspect: the inspector gave no bar frame\n");
        return 2;
    }
    double barWidth = [frame[2] doubleValue];
    double barHeight = [frame[3] doubleValue];
    double itemsWidth = 10.0; /* the margin at the bar's right edge */
    for (NSDictionary *extra in snapshot[@"extras"]) {
        if (![extra[@"hidden"] boolValue]) {
            /* The inspector reports the title width; the bar adds an icon
             * and padding to every item (about 28 px, see the layout
             * tests of Menu), so 32 px each keeps the grab clear of text
             * that changes by itself. */
            itemsWidth += [extra[@"width"] doubleValue] + 32.0;
        }
    }
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        fprintf(stderr, "menu-inspect: cannot open the display\n");
        return 2;
    }
    int screenHeight = DisplayHeight(display, DefaultScreen(display));
    int width = (int)(barWidth - itemsWidth);
    int height = (int)barHeight;
    int y = screenHeight - (int)([frame[1] doubleValue] + barHeight);
    if (width < 1 || height < 1 || y < 0) {
        fprintf(stderr, "menu-inspect: bad grab area %dx%d at y %d\n", width, height, y);
        XCloseDisplay(display);
        return 2;
    }
    XImage *image = XGetImage(display, DefaultRootWindow(display), 0, y, (unsigned)width,
                              (unsigned)height, AllPlanes, ZPixmap);
    if (image == NULL) {
        fprintf(stderr, "menu-inspect: XGetImage failed\n");
        XCloseDisplay(display);
        return 2;
    }
    FILE *out = fopen(path, "wb");
    if (out == NULL) {
        fprintf(stderr, "menu-inspect: cannot write %s\n", path);
        XDestroyImage(image);
        XCloseDisplay(display);
        return 2;
    }
    fprintf(out, "P6\n%d %d\n255\n", width, height);
    unsigned long rMask = image->red_mask;
    unsigned long gMask = image->green_mask;
    unsigned long bMask = image->blue_mask;
    int rShift = 0;
    int gShift = 0;
    int bShift = 0;
    while (rMask != 0 && ((rMask >> rShift) & 1UL) == 0) {
        rShift++;
    }
    while (gMask != 0 && ((gMask >> gShift) & 1UL) == 0) {
        gShift++;
    }
    while (bMask != 0 && ((bMask >> bShift) & 1UL) == 0) {
        bShift++;
    }
    for (int row = 0; row < height; row++) {
        for (int column = 0; column < width; column++) {
            unsigned long pixel = XGetPixel(image, column, row);
            unsigned char rgb[3];
            rgb[0] = (unsigned char)((pixel & rMask) >> rShift);
            rgb[1] = (unsigned char)((pixel & gMask) >> gShift);
            rgb[2] = (unsigned char)((pixel & bMask) >> bShift);
            fwrite(rgb, 1, 3, out);
        }
    }
    int failed = fclose(out) != 0;
    XDestroyImage(image);
    XCloseDisplay(display);
    return failed ? 2 : 0;
}

/* Two PPM files as written by Grab: the header and then width * height * 3
 * bytes.  Prints the first pixel that differs. */
static int SamePPM(NSData *a, NSData *b)
{
    if ([a length] != [b length]) {
        printf("size differs: %lu bytes against %lu bytes\n", (unsigned long)[a length],
               (unsigned long)[b length]);
        return 1;
    }
    const unsigned char *pa = [a bytes];
    const unsigned char *pb = [b bytes];
    int width = 0;
    int height = 0;
    int headerLength = 0;
    if (sscanf((const char *)pa, "P6\n%d %d\n255\n%n", &width, &height, &headerLength) < 2
        || width < 1) {
        fprintf(stderr, "menu-inspect: not a PPM file written by grab\n");
        return 2;
    }
    NSUInteger differing = 0;
    NSUInteger first = NSNotFound;
    for (NSUInteger i = (NSUInteger)headerLength; i + 2 < [a length]; i += 3) {
        if (memcmp(pa + i, pb + i, 3) != 0) {
            if (first == NSNotFound) {
                first = i;
            }
            differing++;
        }
    }
    if (differing == 0) {
        return 0;
    }
    NSUInteger pixel = (first - (NSUInteger)headerLength) / 3;
    printf("%lu pixels differ, the first at x=%lu y=%lu: %d,%d,%d against %d,%d,%d\n",
           (unsigned long)differing, (unsigned long)(pixel % (NSUInteger)width),
           (unsigned long)(pixel / (NSUInteger)width), pa[first], pa[first + 1], pa[first + 2],
           pb[first], pb[first + 1], pb[first + 2]);
    return 1;
}

/* Two tree files: the first line that differs, with its number. */
static int SameTree(NSString *a, NSString *b)
{
    NSArray *linesA = [a componentsSeparatedByString:@"\n"];
    NSArray *linesB = [b componentsSeparatedByString:@"\n"];
    NSUInteger count = MIN([linesA count], [linesB count]);
    for (NSUInteger i = 0; i < count; i++) {
        if (![linesA[i] isEqualToString:linesB[i]]) {
            printf("line %lu: \"%s\" against \"%s\"\n", (unsigned long)(i + 1),
                   [[linesA[i] stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceCharacterSet]] UTF8String],
                   [[linesB[i] stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceCharacterSet]] UTF8String]);
            return 1;
        }
    }
    if ([linesA count] != [linesB count]) {
        printf("line %lu: one file ends, the other goes on\n", (unsigned long)(count + 1));
        return 1;
    }
    return 0;
}

static int Same(const char *pathA, const char *pathB)
{
    NSData *a = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:pathA]];
    NSData *b = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:pathB]];
    if (a == nil || b == nil) {
        fprintf(stderr, "menu-inspect: cannot read %s\n", a == nil ? pathA : pathB);
        return 2;
    }
    if ([a length] >= 2 && memcmp([a bytes], "P6", 2) == 0) {
        return SamePPM(a, b);
    }
    NSString *textA = [[NSString alloc] initWithData:a encoding:NSUTF8StringEncoding];
    NSString *textB = [[NSString alloc] initWithData:b encoding:NSUTF8StringEncoding];
    if (textA == nil || textB == nil) {
        fprintf(stderr, "menu-inspect: files are neither PPM nor UTF-8 text\n");
        return 2;
    }
    return SameTree(textA, textB);
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSString *command = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"snapshot";
        if ([command isEqualToString:@"now"]) {
            struct timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            printf("%.3f\n", (double)now.tv_sec * 1000.0 + (double)now.tv_nsec / 1.0e6);
            return 0;
        }
        if ([command isEqualToString:@"same"]) {
            if (argc < 4) {
                fprintf(stderr, "usage: menu-inspect same A B\n");
                return 64;
            }
            return Same(argv[2], argv[3]);
        }
        id proxy = [NSConnection rootProxyForConnectionWithRegisteredName:ServiceName()
                                                                     host:nil
                                                          usingNameServer:[NSMessagePortNameServer sharedInstance]];
        if (proxy == nil) {
            fprintf(stderr, "menu-inspect: no inspector answers as %s\n", [ServiceName() UTF8String]);
            return 2;
        }
        [proxy setProtocolForProxy:@protocol(MenuInspecting)];
        id<MenuInspecting> inspector = (id<MenuInspecting>)proxy;
        if ([command isEqualToString:@"snapshot"]) {
            return PrintJSON([inspector snapshot]);
        }
        if ([command isEqualToString:@"events"]) {
            unsigned long since = argc > 2 ? strtoul(argv[2], NULL, 10) : 0;
            return PrintJSON([inspector eventsSince:since]);
        }
        if ([command isEqualToString:@"tree"]) {
            NSError *error = nil;
            NSData *data = [NSJSONSerialization
                dataWithJSONObject:ComparableTree([inspector snapshot])
                           options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                             error:&error];
            if (data == nil) {
                fprintf(stderr, "menu-inspect: %s\n", [[error description] UTF8String]);
                return 1;
            }
            fwrite([data bytes], 1, [data length], stdout);
            fputc('\n', stdout);
            return 0;
        }
        if ([command isEqualToString:@"outline"]) {
            PrintOutline([inspector snapshot][@"menu"][@"items"], 0, YES);
            return 0;
        }
        if ([command isEqualToString:@"grab"]) {
            if (argc < 3) {
                fprintf(stderr, "usage: menu-inspect grab FILE\n");
                return 64;
            }
            return Grab([inspector snapshot], argv[2]);
        }
        fprintf(stderr,
                "usage: menu-inspect snapshot | events [INDEX] | now | tree | outline | grab FILE | same A B\n");
        return 64;
    }
}
