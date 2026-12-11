/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLBars.h"
#import "PLGlyphs.h"

// The colors the theme draws toolbars with
static NSColor *barBottomColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.82 alpha:1.0];
}

static NSColor *barTopColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.92 alpha:1.0];
}

@implementation PLBarView

- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)rect
{
    NSRect b = [self bounds];
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:barBottomColor() endingColor:barTopColor()];
    [g drawInRect:b angle:[self isFlipped] ? -90.0 : 90.0];
    [[NSColor gridColor] set];
    BOOL top = _hairlineAtTop != [self isFlipped];
    NSRectFill(top ? NSMakeRect(0, NSMaxY(b) - 1, NSWidth(b), 1) : NSMakeRect(0, 0, NSWidth(b), 1));
}

@end

NSButton *PLMakeBarButton(NSString *glyph, id target, SEL action, NSString *toolTip)
{
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BEVEL_BUTTON_WIDTH,
                                                             METRICS_BEVEL_BUTTON_HEIGHT)];
    [b setButtonType:NSMomentaryPushInButton];
    [b setBezelStyle:NSRegularSquareBezelStyle];
    [b setImage:[PLGlyphs imageNamed:glyph size:METRICS_BEVEL_ICON_SIDE color:nil]];
    [b setImagePosition:NSImageOnly];
    [b setTarget:target];
    [b setAction:action];
    [b setToolTip:toolTip];
    return b;
}

CGFloat PLPlaceInBar(NSArray *views, NSView *bar, CGFloat x)
{
    CGFloat height = NSHeight([bar bounds]);
    for (NSView *v in views) {
        [v setFrameOrigin:NSMakePoint(x, floor((height - NSHeight([v frame])) / 2))];
        [bar addSubview:v];
        x = NSMaxX([v frame]) + METRICS_SPACE_8;
    }
    return x;
}
