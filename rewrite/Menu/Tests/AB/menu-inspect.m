/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Prints what the running Menu's inspector answers, for the A/B scripts:
 *
 *   menu-inspect snapshot          what the bar shows now, as JSON
 *   menu-inspect events [INDEX]    the events since INDEX (default 0), JSON
 *   menu-inspect lines [INDEX]     the same, one event per line: time, kind,
 *                                  then key=value
 *   menu-inspect now               this machine's monotonic milliseconds,
 *                                  the clock the events carry
 *   menu-inspect tree              the shown state and the menu tree only,
 *                                  in a form two runs can be compared in
 *   menu-inspect toptree           the same with the bar's top level only
 *   menu-inspect sources           each top-level menu and its source
 *                                  (title, a tab, the source or "-")
 *   menu-inspect outline           the menu titles, one per line, indented by
 *                                  level, without the system menu
 *   menu-inspect grab FILE         the bar's own part of the screen (left
 *                                  edge to the status items) as a binary PPM
 *   menu-inspect covered           exit 0 (and print it) when a window of
 *                                  another program lies over the bar
 *   menu-inspect titles            where the bar's titles are, from its
 *                                  pixels: "X Y" per title, screen
 *                                  coordinates, the system menu first
 *   menu-inspect same A B          exit 0 when two tree files or two PPM
 *                                  files are equal, else print the first
 *                                  difference and exit 1; two grabs of
 *                                  different widths that are equal on the
 *                                  common width: print that and exit 3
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

/* The comparable tree with only the bar's top level: each top-level item
 * keeps its keys, its submenu only its title.  For a step whose submenu
 * contents are known to race (see real/menu-restart.sh). */
static NSDictionary *TopLevelTree(NSDictionary *snapshot)
{
    NSMutableDictionary *tree = [ComparableTree(snapshot) mutableCopy];
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *item in tree[@"menu"][@"items"]) {
        NSMutableDictionary *top = [item mutableCopy];
        if (top[@"submenu"] != nil) {
            top[@"submenu"] = @{@"title": top[@"submenu"][@"title"] ?: @""};
        }
        [items addObject:top];
    }
    if (tree[@"menu"] != nil) {
        NSMutableDictionary *menu = [tree[@"menu"] mutableCopy];
        menu[@"items"] = items;
        tree[@"menu"] = menu;
    }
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

/* The bar's part of the screen that the status items do not touch, read
 * from the root window.  The bar frame and the item widths come from the
 * inspector; X coordinates grow downwards, the bar frame's origin is at the
 * bottom.  Sets *top to the screen row of the image's first line.  Returns
 * NULL (after a message) when the display or the area is not usable; the
 * caller closes *display and destroys the image. */
enum { GrabMinimumItemsWidth = 64 };

static XImage *CaptureBar(NSDictionary *snapshot, Display **display, int *top)
{
    NSArray *frame = snapshot[@"barFrame"];
    if ([frame count] < 4) {
        fprintf(stderr, "menu-inspect: the inspector gave no bar frame\n");
        return NULL;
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
    /* The old Menu always shows the extras that ask to be on by default
       (the notifications item; an empty -GSMenuExtraEnabled list, which
       session.sh passes, turns off only the others), the rewrite has none
       yet: leaving out at least this much grabs both Menus the same size. */
    if (itemsWidth < GrabMinimumItemsWidth) {
        itemsWidth = GrabMinimumItemsWidth;
    }
    *display = XOpenDisplay(NULL);
    if (*display == NULL) {
        fprintf(stderr, "menu-inspect: cannot open the display\n");
        return NULL;
    }
    int screenHeight = DisplayHeight(*display, DefaultScreen(*display));
    int width = (int)(barWidth - itemsWidth);
    int height = (int)barHeight;
    int y = screenHeight - (int)([frame[1] doubleValue] + barHeight);
    if (width < 1 || height < 1 || y < 0) {
        fprintf(stderr, "menu-inspect: bad grab area %dx%d at y %d\n", width, height, y);
        XCloseDisplay(*display);
        *display = NULL;
        return NULL;
    }
    XImage *image = XGetImage(*display, DefaultRootWindow(*display), 0, y, (unsigned)width,
                              (unsigned)height, AllPlanes, ZPixmap);
    if (image == NULL) {
        fprintf(stderr, "menu-inspect: XGetImage failed\n");
        XCloseDisplay(*display);
        *display = NULL;
        return NULL;
    }
    *top = y;
    return image;
}

static int Grab(NSDictionary *snapshot, const char *path)
{
    Display *display = NULL;
    int top = 0;
    XImage *image = CaptureBar(snapshot, &display, &top);
    if (image == NULL) {
        return 2;
    }
    int width = image->width;
    int height = image->height;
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

/* Whether a window of another program lies over the bar, stacked above it
 * (a program still placing its windows maps them for a moment at the top
 * of the screen):
 * prints the first such window and returns 0, else returns 1.  Windows of
 * Menu (class "Menu": the bar, its open menus) do not count. */
static int Covered(NSDictionary *snapshot)
{
    NSArray *frame = snapshot[@"barFrame"];
    if ([frame count] < 4) {
        fprintf(stderr, "menu-inspect: the inspector gave no bar frame\n");
        return 2;
    }
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        fprintf(stderr, "menu-inspect: cannot open the display\n");
        return 2;
    }
    int screenHeight = DisplayHeight(display, DefaultScreen(display));
    int barTop = screenHeight - (int)([frame[1] doubleValue] + [frame[3] doubleValue]);
    int barBottom = barTop + (int)[frame[3] doubleValue];
    int barRight = (int)[frame[0] doubleValue] + (int)[frame[2] doubleValue];
    Window root = 0;
    Window parent = 0;
    Window *children = NULL;
    unsigned int count = 0;
    int found = 1;
    BOOL barSeen = NO;
    if (XQueryTree(display, DefaultRootWindow(display), &root, &parent, &children, &count)) {
        for (unsigned int i = 0; i < count && found != 0; i++) {
            XWindowAttributes attributes;
            if (!XGetWindowAttributes(display, children[i], &attributes)
                || attributes.map_state != IsViewable || attributes.class != InputOutput) {
                continue;
            }
            if (attributes.y >= barBottom || attributes.y + attributes.height <= barTop
                || attributes.x >= barRight || attributes.x + attributes.width <= 0) {
                continue;
            }
            XClassHint hint = {NULL, NULL};
            BOOL menu = NO;
            if (XGetClassHint(display, children[i], &hint)) {
                menu = hint.res_class != NULL && strcmp(hint.res_class, "Menu") == 0;
                XFree(hint.res_name);
                XFree(hint.res_class);
            }
            /* Children come bottom to top: only what is stacked above
             * the bar hides part of it (the desktop lies below). */
            if (menu) {
                barSeen = YES;
            } else if (barSeen) {
                printf("0x%lx %dx%d+%d+%d\n", (unsigned long)children[i], attributes.width,
                       attributes.height, attributes.x, attributes.y);
                found = 0;
            }
        }
        if (children != NULL) {
            XFree(children);
        }
    }
    XCloseDisplay(display);
    return found;
}

/* Where the titles of the bar are, read from its pixels: the inspector
 * gives the menu tree but no positions, and the bar's background is the
 * same along each row (the gradient runs from top to bottom), so a column
 * holding a pixel unlike its row's most common one is part of a title.
 * Columns closer than TitleGap belong to one title (the space between two
 * words is about 4 px, between two titles about 20).  Prints "X Y", the
 * middle of each title in screen coordinates, left to right, the system
 * menu first. */
enum { TitleEdge = 8, TitleGap = 10, TitleContrast = 60 };

static int Titles(NSDictionary *snapshot)
{
    Display *display = NULL;
    int top = 0;
    XImage *image = CaptureBar(snapshot, &display, &top);
    if (image == NULL) {
        return 2;
    }
    int width = image->width;
    int height = image->height;
    unsigned char *ink = calloc((size_t)width, 1);
    unsigned long *values = calloc((size_t)width, sizeof(unsigned long));
    if (ink == NULL || values == NULL) {
        free(ink);
        free(values);
        XDestroyImage(image);
        XCloseDisplay(display);
        return 2;
    }
    for (int row = 0; row < height; row++) {
        /* The row's background: the most common value, by a vote over the
         * columns that leaves out the rounded corners at the left edge. */
        unsigned long background = 0;
        int best = 0;
        for (int column = TitleEdge; column < width; column++) {
            values[column] = XGetPixel(image, column, row);
        }
        for (int column = TitleEdge; column < width; column += 16) {
            int count = 0;
            for (int other = TitleEdge; other < width; other += 4) {
                if (values[other] == values[column]) {
                    count++;
                }
            }
            if (count > best) {
                best = count;
                background = values[column];
            }
        }
        for (int column = TitleEdge; column < width; column++) {
            unsigned long v = values[column];
            int d = abs((int)((v >> 16) & 0xff) - (int)((background >> 16) & 0xff))
                + abs((int)((v >> 8) & 0xff) - (int)((background >> 8) & 0xff))
                + abs((int)(v & 0xff) - (int)(background & 0xff));
            if (d > TitleContrast) {
                ink[column] = 1;
            }
        }
    }
    int start = -1;
    int end = -1;
    int middleY = top + height / 2;
    for (int column = TitleEdge; column <= width; column++) {
        BOOL inked = column < width && ink[column];
        if (inked) {
            if (start < 0) {
                start = column;
            }
            end = column;
        } else if (start >= 0 && (column == width || column - end > TitleGap)) {
            printf("%d %d\n", (start + end) / 2, middleY);
            start = -1;
        }
    }
    free(ink);
    free(values);
    XDestroyImage(image);
    XCloseDisplay(display);
    return 0;
}

/* Two PPM files as written by Grab: the header and then width * height * 3
 * bytes.  Prints the first pixel that differs.  Grabs of different widths
 * and the same height are compared on their common width from the left:
 * the grab ends where the status items begin by the widths the inspector
 * reports, and the old Menu reports some items' title width where MenuNext
 * reports the whole item's (R1).  Equal there, it says so and returns 3. */
static BOOL ReadPPMHeader(NSData *data, int *width, int *height, int *headerLength)
{
    char header[64];
    NSUInteger length = MIN([data length], sizeof(header) - 1);
    memcpy(header, [data bytes], length);
    header[length] = '\0';
    return sscanf(header, "P6\n%d %d\n255\n%n", width, height, headerLength) >= 2
        && *width > 0 && *height > 0 && *headerLength > 0
        && [data length] >= (NSUInteger)*headerLength + (NSUInteger)*width * (NSUInteger)*height * 3;
}

static int SamePPM(NSData *a, NSData *b)
{
    int widthA = 0, heightA = 0, headerA = 0;
    int widthB = 0, heightB = 0, headerB = 0;
    if (!ReadPPMHeader(a, &widthA, &heightA, &headerA)
        || !ReadPPMHeader(b, &widthB, &heightB, &headerB)) {
        fprintf(stderr, "menu-inspect: not a PPM file written by grab\n");
        return 2;
    }
    if (heightA != heightB) {
        printf("size differs: %dx%d against %dx%d\n", widthA, heightA, widthB, heightB);
        return 1;
    }
    const unsigned char *pa = (const unsigned char *)[a bytes] + headerA;
    const unsigned char *pb = (const unsigned char *)[b bytes] + headerB;
    int width = MIN(widthA, widthB);
    NSUInteger differing = 0;
    int firstX = -1, firstY = -1;
    for (int y = 0; y < heightA; y++) {
        for (int x = 0; x < width; x++) {
            const unsigned char *ca = pa + ((NSUInteger)y * (NSUInteger)widthA + (NSUInteger)x) * 3;
            const unsigned char *cb = pb + ((NSUInteger)y * (NSUInteger)widthB + (NSUInteger)x) * 3;
            if (memcmp(ca, cb, 3) != 0) {
                if (firstX < 0) {
                    firstX = x;
                    firstY = y;
                }
                differing++;
            }
        }
    }
    if (differing == 0) {
        if (widthA != widthB) {
            printf("equal on the common width (%d px wide against %d px)\n", widthA, widthB);
            return 3;
        }
        return 0;
    }
    const unsigned char *ca = pa + ((NSUInteger)firstY * (NSUInteger)widthA + (NSUInteger)firstX) * 3;
    const unsigned char *cb = pb + ((NSUInteger)firstY * (NSUInteger)widthB + (NSUInteger)firstX) * 3;
    printf("%s%lu pixels differ, the first at x=%d y=%d: %d,%d,%d against %d,%d,%d\n",
           widthA != widthB ? "on the common width, " : "", (unsigned long)differing, firstX,
           firstY, ca[0], ca[1], ca[2], cb[0], cb[1], cb[2]);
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
        /* Menu answers only from its default run loop mode: while one of
         * its menus is open it does not, and a script waiting forever would
         * hold the open menu too.  Give up after 10 s instead. */
        NSConnection *connection = [proxy connectionForProxy];
        [connection setReplyTimeout:10.0];
        [connection setRequestTimeout:10.0];
        [proxy setProtocolForProxy:@protocol(MenuInspecting)];
        id<MenuInspecting> inspector = (id<MenuInspecting>)proxy;
        if ([command isEqualToString:@"snapshot"]) {
            return PrintJSON([inspector snapshot]);
        }
        if ([command isEqualToString:@"events"]) {
            unsigned long since = argc > 2 ? strtoul(argv[2], NULL, 10) : 0;
            return PrintJSON([inspector eventsSince:since]);
        }
        if ([command isEqualToString:@"lines"]) {
            /* The events one per line, for awk: the time, the kind, then
             * the other keys as key=value in sorted order. */
            unsigned long since = argc > 2 ? strtoul(argv[2], NULL, 10) : 0;
            for (NSDictionary *event in [inspector eventsSince:since][@"events"]) {
                printf("%.3f %s", [event[@"time"] doubleValue],
                       [[event[@"kind"] description] UTF8String]);
                NSArray *keys = [[event allKeys] sortedArrayUsingSelector:@selector(compare:)];
                for (NSString *key in keys) {
                    if (![key isEqualToString:@"time"] && ![key isEqualToString:@"kind"]) {
                        printf(" %s=%s", [key UTF8String], [[event[key] description] UTF8String]);
                    }
                }
                printf("\n");
            }
            return 0;
        }
        if ([command isEqualToString:@"tree"] || [command isEqualToString:@"toptree"]) {
            NSError *error = nil;
            NSDictionary *snapshot = [inspector snapshot];
            NSDictionary *tree = [command isEqualToString:@"tree"] ? ComparableTree(snapshot)
                                                                  : TopLevelTree(snapshot);
            NSData *data = [NSJSONSerialization
                dataWithJSONObject:tree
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
        if ([command isEqualToString:@"sources"]) {
            /* Each top-level menu of the bar and the source that gave it
             * ("-" when the inspector names none). */
            for (NSDictionary *item in [inspector snapshot][@"menu"][@"items"]) {
                if (![item[@"separator"] boolValue]) {
                    printf("%s\t%s\n", [(item[@"title"] ?: @"") UTF8String],
                           [(item[@"source"] ?: @"-") UTF8String]);
                }
            }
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
        if ([command isEqualToString:@"covered"]) {
            return Covered([inspector snapshot]);
        }
        if ([command isEqualToString:@"titles"]) {
            return Titles([inspector snapshot]);
        }
        fprintf(stderr,
                "usage: menu-inspect snapshot | events [INDEX] | lines [INDEX] | now | tree | toptree |\n"
                "       sources | outline | grab FILE | covered | titles | same A B\n");
        return 64;
    }
}
