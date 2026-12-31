/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWProgressRow.h"

/* The measurements and font sizes of the file manager's progress window. */
static const CGFloat BWRowWidth = 460.0;
static const CGFloat BWRowSideMargin = 24.0;
static const CGFloat BWRowIconSide = 32.0;
static const CGFloat BWRowSpace8 = 8.0;
static const CGFloat BWRowSpace12 = 12.0;
static const CGFloat BWRowLineGap = 4.0;
static const CGFloat BWRowStopSide = 14.0;
static const CGFloat BWRowTitleFontSize = 12.0;
static const CGFloat BWRowStatusFontSize = 10.0;

/* A label of one line: the text field cell needs a little more than the
 * font's line height for its own inset. */
static CGFloat lineHeight(CGFloat fontSize)
{
    return ceil([[NSFont systemFontOfSize:fontSize] defaultLineHeightForFont]) + 2.0;
}

static CGFloat rowHeight(void)
{
    return BWRowSpace12 + lineHeight(BWRowTitleFontSize) + BWRowLineGap +
           NSProgressIndicatorPreferredThickness + BWRowLineGap + lineHeight(BWRowStatusFontSize) +
           BWRowSpace12;
}

static NSTextField *rowLabel(NSRect frame, CGFloat fontSize)
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];

    [field setEditable:NO];
    [field setSelectable:NO];
    [field setBezeled:NO];
    [field setBordered:NO];
    [field setDrawsBackground:NO];
    [field setFont:[NSFont systemFontOfSize:fontSize]];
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
    BOOL _stopHidden;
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
        CGFloat titleH = lineHeight(BWRowTitleFontSize);
        CGFloat barY = BWRowSpace12 + titleH + BWRowLineGap;
        CGFloat barW = textW - BWRowSpace8 - BWRowStopSide;
        CGFloat stopY = barY + (NSProgressIndicatorPreferredThickness - BWRowStopSide) / 2.0;

        [self setAutoresizingMask:NSViewWidthSizable];

        /* An odd point goes above the icon, as in the file manager. */
        _iconView = [[NSImageView alloc]
            initWithFrame:NSMakeRect(BWRowSideMargin,
                                     ceil((NSHeight(frame) - BWRowIconSide) / 2.0),
                                     BWRowIconSide, BWRowIconSide)];
        [_iconView setImageScaling:NSImageScaleProportionallyUpOrDown];
        [_iconView setEditable:NO];
        [self addSubview:_iconView];
        [_iconView release];

        _titleField = rowLabel(NSMakeRect(textX, BWRowSpace12, textW, titleH),
                               BWRowTitleFontSize);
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

        _statusField = rowLabel(
            NSMakeRect(textX, barY + NSProgressIndicatorPreferredThickness + BWRowLineGap, textW,
                       lineHeight(BWRowStatusFontSize)),
            BWRowStatusFontSize);
        [self addSubview:_statusField];
        [_statusField release];
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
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

- (void)setStopHidden:(BOOL)flag
{
    _stopHidden = flag;
    [_stopButton setHidden:flag || [_bar isHidden]];
}

- (void)setProgressHidden:(BOOL)flag
{
    if (flag != [_bar isHidden]) {
        /* Half of what the bar takes, off the way to each line. */
        CGFloat inset = (NSProgressIndicatorPreferredThickness + BWRowLineGap) / 2.0;
        NSPoint title = [_titleField frame].origin;
        NSPoint status = [_statusField frame].origin;
        title.y += flag ? inset : -inset;
        status.y -= flag ? inset : -inset;
        [_titleField setFrameOrigin:title];
        [_statusField setFrameOrigin:status];
        [_bar setHidden:flag];
        [self setNeedsDisplay:YES];
    }
    [_stopButton setHidden:flag || _stopHidden];
}

- (void)setStatusColor:(NSColor *)color
{
    [_statusField setTextColor:(color != nil) ? color : [NSColor controlTextColor]];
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
