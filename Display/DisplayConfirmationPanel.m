/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "DisplayConfirmationPanel.h"
#import "AppearanceMetrics.h"

static NSTextField *
DisplayPanelText(NSString *text, NSFont *font, CGFloat width)
{
    NSTextField *field = [[NSTextField alloc]
        initWithFrame:NSMakeRect(0, 0, width, 0)];
    [field setStringValue:text];
    [field setFont:font];
    [field setBezeled:NO];
    [field setEditable:NO];
    [field setSelectable:NO];
    [field setDrawsBackground:NO];
    [[field cell] setWraps:YES];
    /* GNUstep's cell sizing measures a wrapping cell as one line, so the
     * text is measured at the width it wraps to, less the cell's inset. */
    CGFloat inset = 2.0;
    NSRect fit = [text boundingRectWithSize:NSMakeSize(width - 2 * inset,
                                                       CGFLOAT_MAX)
                                    options:NSStringDrawingUsesLineFragmentOrigin
                                 attributes:@{ NSFontAttributeName : font }];
    [field setFrameSize:NSMakeSize(width, ceil(NSHeight(fit)) + 2 * inset)];
    return [field autorelease];
}

static NSButton *
DisplayPanelButton(NSString *title, id target, SEL action, NSInteger tag)
{
    NSButton *button = [[NSButton alloc] initWithFrame:
        NSMakeRect(0, 0, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [button setTitle:title];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTarget:target];
    [button setAction:action];
    [button setTag:tag];
    return [button autorelease];
}

@implementation DisplayConfirmationPanel

- (id)initWithIcon:(NSImage *)icon
            target:(id)target
      revertAction:(SEL)revertAction
        keepAction:(SEL)keepAction
               tag:(NSInteger)tag
{
    // As wide as an alert: the panel is laid out as the theme lays out one
    CGFloat width = METRICS_ALERT_MIN_WIDTH;
    CGFloat textWidth = width - METRICS_TEXT_LEFT - METRICS_CONTENT_SIDE_MARGIN;

    NSTextField *title = DisplayPanelText(
        PPLocalizedString(@"Keep these display settings?"), METRICS_FONT_SYSTEM_BOLD_13, textWidth);
    NSTextField *message = DisplayPanelText(
        PPLocalizedString(@"If the screen looks wrong, click Revert or wait, and the "
        @"previous settings come back by themselves."),
        METRICS_FONT_SYSTEM_REGULAR_11, textWidth);
    /* Sized for the longest text it will show */
    countdownLabel = [DisplayPanelText(
        PPLocalizedString(@"Reverting in 88 seconds."), METRICS_FONT_SYSTEM_REGULAR_11,
        textWidth) retain];

    CGFloat textHeight = NSHeight([title frame]) + METRICS_TITLE_MESSAGE_GAP
        + NSHeight([message frame]) + METRICS_TITLE_MESSAGE_GAP
        + NSHeight([countdownLabel frame]);
    CGFloat height = METRICS_ICON_TOP + MAX(textHeight, METRICS_ICON_SIDE)
        + METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT
        + METRICS_CONTENT_BOTTOM_MARGIN;

    self = [super initWithContentRect:NSMakeRect(0, 0, width, height)
                            styleMask:NSTitledWindowMask
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self == nil) {
        return nil;
    }
    [self setTitle:PPLocalizedString(@"Display Settings Changed")];
    [self setLevel:NSFloatingWindowLevel];
    [self setHidesOnDeactivate:NO];
    [self setReleasedWhenClosed:NO];
    NSView *content = [self contentView];

    NSImageView *iconView = [[NSImageView alloc] initWithFrame:
        NSMakeRect(METRICS_ICON_LEFT,
                   height - METRICS_ICON_TOP - METRICS_ICON_SIDE,
                   METRICS_ICON_SIDE, METRICS_ICON_SIDE)];
    [iconView setImage:icon];
    [iconView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [content addSubview:iconView];
    [iconView release];

    /* The title lines up with the top of the icon */
    CGFloat y = height - METRICS_ICON_TOP;
    for (NSTextField *text in @[ title, message, countdownLabel ]) {
        y -= NSHeight([text frame]);
        [text setFrameOrigin:NSMakePoint(METRICS_TEXT_LEFT, y)];
        [content addSubview:text];
        y -= METRICS_TITLE_MESSAGE_GAP;
    }

    /* Keep is the default: whoever can read this sees the new settings
     * working and confirms them with Return. Someone who cannot read the
     * screen is covered by the countdown, and Escape reverts at once. */
    NSButton *keep = DisplayPanelButton(PPLocalizedString(@"Keep"), target, keepAction, tag);
    [keep setKeyEquivalent:@"\r"];
    [keep setFrameOrigin:NSMakePoint(
        width - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH,
        METRICS_CONTENT_BOTTOM_MARGIN)];
    [content addSubview:keep];

    NSButton *revert = DisplayPanelButton(PPLocalizedString(@"Revert"), target, revertAction, tag);
    [revert setKeyEquivalent:@"\e"];
    [revert setFrameOrigin:NSMakePoint(
        NSMinX([keep frame]) - METRICS_BUTTON_HORIZ_INTERSPACE
            - METRICS_BUTTON_MIN_WIDTH,
        METRICS_CONTENT_BOTTOM_MARGIN)];
    [content addSubview:revert];

    [self setDefaultButtonCell:[keep cell]];
    return self;
}

- (void)dealloc
{
    [countdownLabel release];
    [super dealloc];
}

- (void)setSecondsLeft:(int)seconds
{
    [countdownLabel setStringValue:(seconds == 1)
        ? PPLocalizedString(@"Reverting in 1 second.")
        : [NSString stringWithFormat:PPLocalizedString(@"Reverting in %d seconds."), seconds]];
}

@end
