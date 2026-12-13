/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLAdjustPanel.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 320.0;
static const CGFloat kLabelWidth = 76.0;

@implementation PLAdjustPanel {
    NSPanel *_panel;
    NSSlider *_sliders[3];
    NSTextField *_numbers[3];
    NSButton *_reset;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        [self build];
    }
    return self;
}

- (void)build
{
    PLFormView *form = [[PLFormView alloc] initWithWidth:kPanelWidth margin:METRICS_SPACE_16];
    form.labelWidth = kLabelWidth;
    NSArray *names = @[NSLocalizedString(@"Brightness:", nil), NSLocalizedString(@"Contrast:", nil), NSLocalizedString(@"Saturation:", nil)];
    CGFloat numberWidth = 36;
    CGFloat sliderWidth = [form rowWidth] - kLabelWidth - METRICS_SPACE_8 - METRICS_SPACE_12 - numberWidth;
    for (NSUInteger i = 0; i < 3; i++) {
        NSSlider *s = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, sliderWidth, METRICS_SLIDER_HEIGHT)];
        [s setMinValue:-1];
        [s setMaxValue:1];
        [s setDoubleValue:0];
        [s setContinuous:YES];
        [s setTarget:self];
        [s setAction:@selector(sliderMoved:)];
        [s setTag:(NSInteger)i];
        NSTextField *n = PLMakeLabel(@"0", METRICS_FONT_SYSTEM_REGULAR_11);
        [n setAlignment:NSRightTextAlignment];
        [n setFrameSize:NSMakeSize(numberWidth, METRICS_SMALL_ROW_HEIGHT)];
        _sliders[i] = s;
        _numbers[i] = n;
        [form addLabel:names[i] controls:@[s, n]];
        [form addSpace:METRICS_SPACE_8];
    }
    [form addSpace:METRICS_SPACE_8];
    _reset = PLMakePushButton(NSLocalizedString(@"Reset", nil), self, @selector(reset:));
    [form addView:_reset x:[form rowWidth] - NSWidth([_reset frame])];
    CGFloat height = [form finish];

    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Adjust", nil)];
    [_panel setFloatingPanel:YES];
    [_panel setBecomesKeyOnlyIfNeeded:YES];
    [_panel setHidesOnDeactivate:YES];
    [_panel setReleasedWhenClosed:NO];
    [_panel setContentView:form];
    [_panel setFrameAutosaveName:@"PictureLibraryAdjust"];
    // The first time at the lower right, away from the photo's middle
    NSRect frame = [_panel frame];
    if (NSMinX(frame) <= 0 && NSMinY(frame) <= 0) {
        NSRect screen = [[NSScreen mainScreen] visibleFrame];
        [_panel setFrameOrigin:NSMakePoint(NSMaxX(screen) - NSWidth(frame) - METRICS_SPACE_24,
                                           NSMinY(screen) + METRICS_ICON_SIDE)];
    }
    PLFitWindowKeepingPlace(_panel, NSMakeSize(kPanelWidth, height));
}

- (NSPanel *)panel
{
    return _panel;
}

- (BOOL)isVisible
{
    return [_panel isVisible];
}

- (void)orderFront
{
    [_panel orderFront:nil];
}

- (void)close
{
    [_panel orderOut:nil];
}

- (double)valueAt:(NSUInteger)i
{
    return [_sliders[i] doubleValue];
}

- (void)setValue:(double)v at:(NSUInteger)i
{
    [_sliders[i] setDoubleValue:v];
    [_numbers[i] setStringValue:[NSString stringWithFormat:@"%+.0f", v * 100]];
    if (fabs(v) < 0.005) {
        [_numbers[i] setStringValue:@"0"];
    }
}

- (double)brightness
{
    return [self valueAt:0];
}

- (double)contrast
{
    return [self valueAt:1];
}

- (double)saturation
{
    return [self valueAt:2];
}

- (void)setBrightness:(double)v
{
    [self setValue:v at:0];
}

- (void)setContrast:(double)v
{
    [self setValue:v at:1];
}

- (void)setSaturation:(double)v
{
    [self setValue:v at:2];
}

- (BOOL)enabled
{
    return [_sliders[0] isEnabled];
}

- (void)setEnabled:(BOOL)enabled
{
    for (NSUInteger i = 0; i < 3; i++) {
        [_sliders[i] setEnabled:enabled];
    }
    [_reset setEnabled:enabled];
}

- (void)sliderMoved:(NSSlider *)sender
{
    [self setValue:[sender doubleValue] at:(NSUInteger)[sender tag]];
    // A continuous slider also sends while it is dragged; the change is
    // kept when the button comes up
    NSEventType type = [[NSApp currentEvent] type];
    BOOL finished = type != NSLeftMouseDragged && type != NSLeftMouseDown;
    [_delegate adjustPanelDidChange:self finished:finished];
}

- (void)reset:(id)sender
{
    for (NSUInteger i = 0; i < 3; i++) {
        [self setValue:0 at:i];
    }
    [_delegate adjustPanelDidChange:self finished:YES];
}

@end
