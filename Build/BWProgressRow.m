/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWProgressRow.h"

/* The file manager's progress window measurements (its AppearanceMetrics
 * PROGRESS and content margin values). */
static const CGFloat BWRowWidth = 460.0;
static const CGFloat BWRowSideMargin = 24.0;
static const CGFloat BWRowIconSide = 32.0;
static const CGFloat BWRowSpace8 = 8.0;
static const CGFloat BWRowSpace12 = 12.0;
static const CGFloat BWRowLineGap = 4.0;
static const CGFloat BWRowStopSide = 14.0;
static const CGFloat BWRowFontSize = 11.0;

static NSFont *rowFont(void)
{
    return [NSFont systemFontOfSize:BWRowFontSize];
}

/* A label of one line: the text field cell needs a little more than the
 * font's line height for its own inset. */
static CGFloat rowTextHeight(void)
{
    return ceil([rowFont() defaultLineHeightForFont]) + 2.0;
}

static CGFloat rowHeight(void)
{
    return BWRowSpace12 + rowTextHeight() + BWRowLineGap + NSProgressIndicatorPreferredThickness +
           BWRowLineGap + rowTextHeight() + BWRowSpace12;
}

static NSTextField *rowLabel(NSRect frame)
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];

    [field setEditable:NO];
    [field setSelectable:NO];
    [field setBezeled:NO];
    [field setBordered:NO];
    [field setDrawsBackground:NO];
    [field setFont:rowFont()];
    [[field cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [field setAutoresizingMask:NSViewWidthSizable];
    return field;
}

@implementation BWProgressRow
{
    NSImageView *_iconView;
    NSTextField *_titleField;
    NSProgressIndicator *_bar;
    NSButton *_stopButton;
    NSTextField *_statusField;
}

+ (NSSize)preferredSize
{
    return NSMakeSize(BWRowWidth, rowHeight());
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        CGFloat textX = BWRowSideMargin + BWRowIconSide + BWRowSpace12;
        CGFloat textW = NSWidth(frame) - textX - BWRowSideMargin;
        CGFloat textH = rowTextHeight();
        CGFloat barY = BWRowSpace12 + textH + BWRowLineGap;
        CGFloat barW = textW - BWRowSpace8 - BWRowStopSide;
        CGFloat stopY = barY + (NSProgressIndicatorPreferredThickness - BWRowStopSide) / 2.0;

        [self setAutoresizingMask:NSViewWidthSizable];

        _iconView = [[NSImageView alloc]
            initWithFrame:NSMakeRect(BWRowSideMargin,
                                     floor((NSHeight(frame) - BWRowIconSide) / 2.0),
                                     BWRowIconSide, BWRowIconSide)];
        [_iconView setImageScaling:NSImageScaleProportionallyUpOrDown];
        [_iconView setEditable:NO];
        [self addSubview:_iconView];
        [_iconView release];

        _titleField = rowLabel(NSMakeRect(textX, BWRowSpace12, textW, textH));
        [self addSubview:_titleField];
        [_titleField release];

        _bar = [[NSProgressIndicator alloc]
            initWithFrame:NSMakeRect(textX, barY, barW, NSProgressIndicatorPreferredThickness)];
        [_bar setStyle:NSProgressIndicatorBarStyle];
        [_bar setMinValue:0.0];
        [_bar setIndeterminate:YES];
        [_bar setAutoresizingMask:NSViewWidthSizable];
        [self addSubview:_bar];
        [_bar release];

        _stopButton = [[NSButton alloc] initWithFrame:NSMakeRect(textX + barW + BWRowSpace8, stopY,
                                                                 BWRowStopSide, BWRowStopSide)];
        [_stopButton setButtonType:NSMomentaryChangeButton];
        [_stopButton setBordered:NO];
        [_stopButton setImagePosition:NSImageOnly];
        [_stopButton setImage:[NSImage imageNamed:@"GSStop"]];
        [_stopButton setToolTip:NSLocalizedString(@"Stop", @"Tool tip of the stop button")];
        [_stopButton setTarget:self];
        [_stopButton setAction:@selector(stop:)];
        [_stopButton setAutoresizingMask:NSViewMinXMargin];
        [self addSubview:_stopButton];
        [_stopButton release];

        _statusField = rowLabel(NSMakeRect(
            textX, barY + NSProgressIndicatorPreferredThickness + BWRowLineGap, textW, textH));
        [_statusField setTextColor:[NSColor disabledControlTextColor]];
        [self addSubview:_statusField];
        [_statusField release];
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
}

/* The file manager draws its rows on the list background, not on the
 * window's own. */
- (void)drawRect:(NSRect)rect
{
    [[NSColor controlBackgroundColor] set];
    NSRectFill(rect);
}

- (void)setIcon:(NSImage *)icon
{
    NSImage *shown = nil;

    /* Drawn once at the size shown: an image view does not scale every
       kind of image representation an application icon comes in. */
    if (icon != nil) {
        shown = [[NSImage alloc] initWithSize:NSMakeSize(BWRowIconSide, BWRowIconSide)];
        [shown lockFocus];
        [icon drawInRect:NSMakeRect(0, 0, BWRowIconSide, BWRowIconSide)
                fromRect:NSZeroRect
               operation:NSCompositeSourceOver
                fraction:1.0];
        [shown unlockFocus];
        [shown autorelease];
    }
    [_iconView setImage:shown];
}

- (void)setTitle:(NSString *)title
{
    [_titleField setStringValue:(title != nil) ? title : @""];
}

- (NSString *)title
{
    return [_titleField stringValue];
}

- (void)setStatus:(NSString *)status
{
    [_statusField setStringValue:(status != nil) ? status : @""];
}

- (NSString *)status
{
    return [_statusField stringValue];
}

- (void)setIndeterminate:(BOOL)flag
{
    if (flag == [_bar isIndeterminate]) {
        return;
    }
    [_bar setIndeterminate:flag];
    if (flag && [self window] != nil) {
        [_bar startAnimation:nil];
    } else {
        [_bar stopAnimation:nil];
    }
}

- (BOOL)isIndeterminate
{
    return [_bar isIndeterminate];
}

- (void)setMaxValue:(double)value
{
    [self setIndeterminate:NO];
    [_bar setMaxValue:(value > 0.0) ? value : 1.0];
    [_bar setDoubleValue:0.0];
}

- (double)maxValue
{
    return [_bar maxValue];
}

- (void)setDoubleValue:(double)value
{
    [_bar setDoubleValue:value];
}

- (double)doubleValue
{
    return [_bar doubleValue];
}

- (void)setStopEnabled:(BOOL)flag
{
    [_stopButton setEnabled:flag];
}

- (BOOL)isStopEnabled
{
    return [_stopButton isEnabled];
}

- (NSButton *)stopButton
{
    return _stopButton;
}

- (NSProgressIndicator *)bar
{
    return _bar;
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    /* An indeterminate bar animates only while it can be seen. */
    if ([_bar isIndeterminate]) {
        if ([self window] != nil) {
            [_bar startAnimation:nil];
        } else {
            [_bar stopAnimation:nil];
        }
    }
}

- (void)stop:(id)sender
{
    [_delegate progressRowDidRequestStop:self];
}

@end
