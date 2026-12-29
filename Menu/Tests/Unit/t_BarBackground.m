/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The bar's background is one piece across its whole width (Q095): the
   bar view paints it, one clear and one theme pass over all of the bar,
   whatever asked for the repaint, and the titles and status items views
   on it draw only their items.  A view in the bar that painted a menu
   background of its own laid a second pass over its frame alone, which
   matches the bar's only while the theme's background looks the same in
   every piece of the bar: a theme whose background changes along the bar
   (a stretched picture, a border at each end) showed a strip, as does any
   difference in the views' frames.  The test theme here makes every pass
   visible: a ramp from left to right over the bounds of the view that asks
   for it.  Needs a display: uses DISPLAY, else starts a private Xvfb. */

#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTheme.h>
#import "Testing.h"
#import "MBBarWindow.h"
#import "MBBarMenuView.h"
#import "MBTestXvfb.h"
#import "GSTestPlainTheme.h"

/* Records every background pass and paints it as a ramp across the view
   that asked, so a second pass over part of the bar leaves a seam. */
@interface RampTheme : GSTheme
{
@public
    NSMutableArray *passes;
}
@end

@implementation RampTheme
- (void)drawMenuRect:(NSRect)rect
              inView:(NSView *)view
        isHorizontal:(BOOL)horizontal
           itemCells:(NSArray *)itemCells
{
    [passes addObject:@[ view, [NSValue valueWithRect:rect] ]];
    NSRect bounds = [view bounds];
    NSRectFillUsingOperation(bounds, NSCompositeClear);
    NSGradient *ramp = [[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithCalibratedWhite:1.0 alpha:0.1]
                  endingColor:[NSColor colorWithCalibratedWhite:1.0 alpha:0.9]];
    [ramp drawInRect:bounds angle:0.0];
    [ramp release];
    /* The items, as the toolkit's own theme draws them after its background. */
    NSUInteger count = [itemCells count];
    for (NSUInteger i = 0; i < count; i++) {
        NSRect cellRect = [(NSMenuView *)view rectOfItemAtIndex:(NSInteger)i];
        if (NSIntersectsRect(rect, cellRect)) {
            [[itemCells objectAtIndex:i] drawWithFrame:cellRect inView:view];
        }
    }
}

/* An item on the bar has no background of its own, as in the desktop's
   theme: what lies under its title is the bar's. */
- (void)drawBorderAndBackgroundForMenuItemCell:(NSMenuItemCell *)cell
                                     withFrame:(NSRect)cellFrame
                                        inView:(NSView *)controlView
                                         state:(GSThemeControlState)state
                                  isHorizontal:(BOOL)isHorizontal
{
}
@end

static NSMenu *MenuWithTitles(NSArray *titles)
{
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Bar background"] autorelease];
    for (NSString *title in titles) {
        [menu addItemWithTitle:title action:NULL keyEquivalent:@""];
    }
    return menu;
}

/* Exactly one pass since the list was emptied, by the bar view and over
   its whole bounds. */
static BOOL OnePassOverTheBar(RampTheme *theme, NSView *bar)
{
    if ([theme->passes count] != 1) {
        return NO;
    }
    NSArray *pass = [theme->passes objectAtIndex:0];
    return [pass objectAtIndex:0] == bar
           && NSContainsRect([[pass objectAtIndex:1] rectValue], [bar bounds]);
}

/* The longest run of device pixels in the given pixel row (from the top)
   where the ramp goes back by more than a small step: 0 when the
   background is one ramp from end to end.  The rounded corners (5 points
   at each end, in device pixels at the window's scale) are left out. */
static NSUInteger SeamInRow(NSBitmapImageRep *rep, NSInteger row, NSInteger corner)
{
    NSInteger width = [rep pixelsWide];
    NSUInteger longest = 0;
    NSUInteger run = 0;
    CGFloat highest = 0.0;
    for (NSInteger x = corner; x < width - corner; x++) {
        NSColor *color = [[rep colorAtX:x y:row]
            colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
        CGFloat value = [color redComponent] * [color alphaComponent];
        if (value < highest - 0.03) {
            run++;
            longest = MAX(longest, run);
        } else {
            run = 0;
            highest = MAX(highest, value);
        }
    }
    return longest;
}

/* Reads the bar back as the screen has it, in device pixels: at a scale
   factor other than 1 (GSScaleFactor) the bitmap is larger than the bar in
   points, so its rows and corners are counted in pixels.  Only the top and
   bottom two pixel rows are read, above and below the items' text. */
static NSUInteger Seam(NSView *bar)
{
    [bar lockFocus];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:[bar bounds]];
    [bar unlockFocus];
    NSInteger height = [rep pixelsHigh];
    CGFloat scale = [rep pixelsWide] / NSWidth([bar bounds]);
    NSInteger corner = (NSInteger)ceil(8.0 * scale);
    NSUInteger seam = MAX(SeamInRow(rep, 1, corner), SeamInRow(rep, height - 2, corner));
    [rep release];
    return seam;
}

int main(void)
{
    NSAutoreleasePool *arp = [[NSAutoreleasePool alloc] init];
    pid_t xvfb = 0;

    START_SET("BarBackground")
    if (getenv("DISPLAY") == NULL) {
        xvfb = MBTestXvfbStart();
    }
    if (getenv("DISPLAY") == NULL) {
        SKIP("no display: set DISPLAY or install Xvfb")
    }
    GSTestUsePlainTheme();
    [NSApplication sharedApplication];
    RampTheme *theme = [[RampTheme alloc] initWithBundle:nil];
    theme->passes = [[NSMutableArray alloc] init];
    [GSTheme setTheme:theme];

    MBBarWindow *window = [[MBBarWindow alloc] initWithContentRect:NSMakeRect(0, 600, 600, 22)
                                                         styleMask:NSBorderlessWindowMask
                                                           backing:NSBackingStoreBuffered
                                                             defer:NO];
    [window setBackgroundColor:[NSColor clearColor]];
    [window setOpaque:NO];
    MBBarView *bar = [[MBBarView alloc] initWithFrame:NSMakeRect(0, 0, 600, 22)];
    [window setContentView:bar];
    /* The titles and, right of them, the status items, as the bar lays
       them out. */
    MBBarMenuView *titles = [[MBBarMenuView alloc] initWithFrame:NSMakeRect(0, 0, 300, 22)];
    [titles setHorizontal:YES];
    [titles setMenu:MenuWithTitles(@[ @"File", @"Edit", @"View" ])];
    [titles sizeToFit];
    [titles setFrame:NSMakeRect(0, 0, 300, 22)];
    [bar addSubview:titles];
    MBBarMenuView *items = [[MBBarMenuView alloc] initWithFrame:NSMakeRect(300, 0, 292, 22)];
    [items setHorizontal:YES];
    [items setMenu:MenuWithTitles(@[ @"12:00" ])];
    [items sizeToFit];
    [items setFrame:NSMakeRect(300, 0, 292, 22)];
    [bar addSubview:items];
    [window orderFront:nil];
    [theme->passes removeAllObjects];
    [window display];

    PASS(OnePassOverTheBar(theme, bar),
         "a repaint of the bar paints its background once, over all of it");
    NSUInteger seam = Seam(bar);
    PASS(seam == 0, "the background is one piece across the bar (seam of %lu px)",
         (unsigned long)seam);

    /* A title that changes while it is shown repaints its own place only;
       the bar still paints its background once, whole. */
    [theme->passes removeAllObjects];
    [titles setNeedsDisplayForItemAtIndex:1];
    [window displayIfNeeded];
    PASS(OnePassOverTheBar(theme, bar),
         "a title repainting itself gets the bar's one background pass");
    seam = Seam(bar);
    PASS(seam == 0, "and the background stays one piece (seam of %lu px)",
         (unsigned long)seam);

    /* So does a status item (the clock ticking). */
    [theme->passes removeAllObjects];
    [items setNeedsDisplayInRect:NSMakeRect(10, 0, 40, 22)];
    [window displayIfNeeded];
    PASS(OnePassOverTheBar(theme, bar),
         "a status item repainting itself gets the bar's one background pass");
    seam = Seam(bar);
    PASS(seam == 0, "and the background stays one piece (seam of %lu px)",
         (unsigned long)seam);

    [window close];
    [GSTheme setTheme:nil];
    END_SET("BarBackground")

    MBTestXvfbStop(xvfb);
    [arp release];
    return 0;
}
