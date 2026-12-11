/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate.h"

// The pictures are made the way Workspace makes them: a square RGBA bitmap
// with a transparent background, the item centered and standing on the
// bottom edge.
static const NSInteger kPictureSize = 256;
static const NSUInteger kItemCount = 20;

@interface AppDelegate ()
@property (strong) NSWindow *window;
@property (strong) ItemFlowView *flowView;
@property (strong) NSArray *images;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    // About the size of the strip Workspace gives the view.
    NSRect frame = NSMakeRect(100, 100, 700, 250);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                             styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
    /* Owned by ARC through this reference; if it were also released on
     * close, -close would release it a second time. */
    [self.window setReleasedWhenClosed:NO];
    [self.window setTitle:@"ItemFlow Demo"];

    self.flowView = [[ItemFlowView alloc] initWithFrame:[[self.window contentView] bounds]];
    [self.flowView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [self.flowView setDataSource:self];
    [self.flowView setDelegate:self];

    [[self.window contentView] addSubview:self.flowView];
    [self.window makeKeyAndOrderFront:nil];

    [self generateImages];
    [self.flowView reloadData];
    // reloadData only sizes the list; the pictures have to be handed over.
    [self.flowView updateTexturesForIndices:
        [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [self.images count])]];

    // -ItemFlowDemoIndex N brings item N to the front, for screenshots.
    NSInteger index = [[NSUserDefaults standardUserDefaults] integerForKey:@"ItemFlowDemoIndex"];
    if (index > 0) {
        [self.flowView setSelectedIndex:(NSUInteger)index];
    }
}

// An image of kPictureSize squared, cleared to transparent and focused for
// drawing.
- (NSImage *)beginPicture {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(kPictureSize, kPictureSize)];
    [image lockFocus];
    [[NSColor clearColor] set];
    NSRectFillUsingOperation(NSMakeRect(0, 0, kPictureSize, kPictureSize), NSCompositeCopy);
    return image;
}

// What was drawn, as the RGBA bitmap Workspace hands over.
- (NSImage *)endPicture:(NSImage *)drawn {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:
        NSMakeRect(0, 0, kPictureSize, kPictureSize)];
    [drawn unlockFocus];
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(kPictureSize, kPictureSize)];
    [image addRepresentation:rep];
    return image;
}

- (void)drawNumber:(NSUInteger)number inRect:(NSRect)rect {
    NSDictionary *attrs = @{NSForegroundColorAttributeName: [NSColor whiteColor],
                            NSFontAttributeName: [NSFont boldSystemFontOfSize:56]};
    NSString *str = [NSString stringWithFormat:@"%lu", (unsigned long)number];
    NSSize size = [str sizeWithAttributes:attrs];
    [str drawAtPoint:NSMakePoint(NSMidX(rect) - size.width / 2, NSMidY(rect) - size.height / 2)
      withAttributes:attrs];
}

- (void)generateImages {
    NSMutableArray *imgs = [NSMutableArray array];
    NSArray *colors = @[[NSColor redColor], [NSColor blueColor], [NSColor greenColor],
                        [NSColor yellowColor], [NSColor purpleColor], [NSColor orangeColor],
                        [NSColor cyanColor], [NSColor magentaColor], [NSColor brownColor], [NSColor grayColor]];
    const CGFloat side = (CGFloat)kPictureSize;

    for (NSUInteger i = 0; i < kItemCount; i++) {
        NSColor *color = colors[i % colors.count];
        NSImage *picture = [self beginPicture];
        NSRect rect;

        switch (i % 3) {
        case 0:
            // A square opaque picture, such as an album cover.
            rect = NSMakeRect(0, 0, side, side);
            [color setFill];
            NSRectFill(rect);
            break;
        case 1:
            // A wide photo: transparent space above it.
            rect = NSMakeRect(0, 0, side, 160);
            [color setFill];
            NSRectFill(rect);
            [[NSColor whiteColor] setStroke];
            [NSBezierPath strokeRect:NSInsetRect(rect, 4, 4)];
            break;
        default:
            // An icon with a transparent border around it.
            rect = NSMakeRect(40, 40, side - 80, side - 80);
            [color setFill];
            [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:24 yRadius:24] fill];
            break;
        }
        [self drawNumber:i inRect:rect];
        [imgs addObject:[self endPicture:picture]];
    }
    self.images = imgs;
}

- (NSUInteger)numberOfItemsInItemFlowView:(ItemFlowView *)view {
    return self.images.count;
}

- (NSImage *)itemFlowView:(ItemFlowView *)view imageAtIndex:(NSUInteger)index {
    return self.images[index];
}

- (void)itemFlowView:(ItemFlowView *)view didSelectItemAtIndex:(NSUInteger)index {
    NSDebugLLog(@"gwcomp", @"Selected index: %lu", (unsigned long)index);
    [self.window setTitle:[NSString stringWithFormat:@"ItemFlow Demo - Selected: %lu", (unsigned long)index]];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

@end
