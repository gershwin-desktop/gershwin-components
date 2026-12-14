/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLEqualizerWindow.h"
#import "SLEqualizer.h"
#import "SLPlaybackController.h"
#import "SLPrompt.h"
#import "SLLayout.h"

static NSString *const kManualName = @"Manual";
static const NSInteger kMakePresetTag = 1;
static const NSInteger kDeletePresetTag = 2;
static const CGFloat kPresetPopUpWidth = 206;
static const CGFloat kSliderLength = 130;
// From one band's slider to the next; each band's name is this wide
static const CGFloat kBandStep = 36;
// Room for the longest mark of the scale, "+12 dB"
static const CGFloat kScaleWidth = 40;

@implementation SLEqualizerWindow
{
    SLPlaybackController *_playback;
    NSPanel *_panel;
    NSButton *_onCheck;
    NSPopUpButton *_presetPopUp;
    NSSlider *_preampSlider;
    NSMutableArray *_bandSliders;
}

- (instancetype)initWithPlayback:(SLPlaybackController *)playback
{
    self = [super init];
    if (self) {
        _playback = playback;
        _bandSliders = [NSMutableArray array];
    }
    return self;
}

static NSTextField *smallLabel(NSString *text, CGFloat width, NSTextAlignment alignment)
{
    NSTextField *label = SLMakeLabel(text, METRICS_FONT_LABEL_10);
    [label setAlignment:alignment];
    [label setFrameSize:NSMakeSize(width, NSHeight([label frame]))];
    return label;
}

- (NSSlider *)verticalSlider
{
    // Upright, a slider is as wide as one lying down is high
    NSSlider *slider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, METRICS_SLIDER_HEIGHT, kSliderLength)];
    [slider setMinValue:-SLEqualizerRange];
    [slider setMaxValue:SLEqualizerRange];
    [slider setDoubleValue:0];
    [slider setContinuous:YES];
    [slider setTarget:self];
    [slider setAction:@selector(sliderMoved:)];
    return slider;
}

- (void)build
{
    NSArray *names = @[@"32", @"64", @"125", @"250", @"500", @"1K", @"2K", @"4K", @"8K", @"16K"];
    CGFloat preampX = METRICS_CONTENT_SIDE_MARGIN + kScaleWidth + METRICS_SPACE_8;
    // The preamp stands apart from the bands it feeds
    CGFloat firstBandX = preampX + METRICS_SLIDER_HEIGHT + METRICS_SPACE_24;
    CGFloat width = firstBandX + (SLEqualizerBandCount - 1) * kBandStep + METRICS_SLIDER_HEIGHT
        + METRICS_CONTENT_SIDE_MARGIN;
    CGFloat nameHeight = NSHeight([smallLabel(@"32", kBandStep, NSCenterTextAlignment) frame]);
    CGFloat sliderY = METRICS_CONTENT_BOTTOM_MARGIN + nameHeight + METRICS_NOTE_GAP;
    CGFloat lineY = sliderY + kSliderLength + METRICS_SPACE_16;
    CGFloat height = lineY + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_TOP_MARGIN;
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                  | NSUtilityWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Equalizer", nil)];
    [_panel setFloatingPanel:YES];
    [_panel setHidesOnDeactivate:YES];
    [_panel setReleasedWhenClosed:NO];
    [_panel setFrameAutosaveName:@"SoundLibraryEqualizer"];
    SLFitWindowKeepingPlace(_panel, NSMakeSize(width, height));
    NSView *content = [_panel contentView];

    _onCheck = SLMakeCheckbox(NSLocalizedString(@"On", nil), self, @selector(toggleOn:));
    [_onCheck setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN,
                                         lineY + floor((METRICS_BUTTON_HEIGHT - METRICS_RADIO_BUTTON_SIZE) / 2))];
    [content addSubview:_onCheck];

    _presetPopUp = SLMakePopUp(@[], kPresetPopUpWidth, self, @selector(presetChosen:));
    [_presetPopUp setFrameOrigin:NSMakePoint(width - METRICS_CONTENT_SIDE_MARGIN - kPresetPopUpWidth, lineY)];
    [content addSubview:_presetPopUp];

    // The dB scale beside the preamp, its marks level with the knob at
    // the top, middle and bottom of its travel
    NSArray *marks = @[NSLocalizedString(@"-12 dB", nil), NSLocalizedString(@"0 dB", nil), NSLocalizedString(@"+12 dB", nil)];
    CGFloat travel = kSliderLength - METRICS_SLIDER_HEIGHT;
    for (NSUInteger i = 0; i < [marks count]; i++) {
        NSTextField *mark = smallLabel(marks[i], kScaleWidth, NSRightTextAlignment);
        CGFloat center = sliderY + METRICS_SLIDER_HEIGHT / 2 + travel * i / ([marks count] - 1);
        [mark setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, floor(center - NSHeight([mark frame]) / 2))];
        [content addSubview:mark];
    }

    _preampSlider = [self verticalSlider];
    [_preampSlider setFrameOrigin:NSMakePoint(preampX, sliderY)];
    [content addSubview:_preampSlider];
    NSTextField *preamp = smallLabel(NSLocalizedString(@"Preamp", nil), kBandStep + METRICS_SPACE_16, NSCenterTextAlignment);
    [preamp setFrameOrigin:NSMakePoint(preampX + floor((METRICS_SLIDER_HEIGHT - NSWidth([preamp frame])) / 2),
                                       METRICS_CONTENT_BOTTOM_MARGIN)];
    [content addSubview:preamp];

    for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
        CGFloat x = firstBandX + i * kBandStep;
        NSSlider *slider = [self verticalSlider];
        [slider setFrameOrigin:NSMakePoint(x, sliderY)];
        [slider setTag:(NSInteger)i];
        [content addSubview:slider];
        [_bandSliders addObject:slider];
        NSTextField *name = smallLabel(names[i], kBandStep, NSCenterTextAlignment);
        [name setFrameOrigin:NSMakePoint(x + floor((METRICS_SLIDER_HEIGHT - kBandStep) / 2),
                                         METRICS_CONTENT_BOTTOM_MARGIN)];
        [content addSubview:name];
    }
}

- (void)show
{
    if (_panel == nil) {
        [self build];
        [_panel center];
    }
    [self refresh];
    [_panel makeKeyAndOrderFront:nil];
}

- (void)fillPresetPopUp
{
    SLEqualizerPreset *current = [_playback equalizerPreset];
    [_presetPopUp removeAllItems];
    NSMenu *menu = [_presetPopUp menu];
    BOOL found = NO;
    BOOL isUserPreset = NO;
    NSArray *builtIn = [SLEqualizerPreset builtInPresets];
    NSArray *user = [_playback userPresets];
    for (NSArray *group in @[builtIn, user]) {
        if (group == user && [user count] > 0) {
            [menu addItem:[NSMenuItem separatorItem]];
        }
        for (SLEqualizerPreset *p in group) {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:p.name action:NULL keyEquivalent:@""];
            [item setRepresentedObject:p];
            [menu addItem:item];
            if (!found && [p isEqual:current]) {
                [_presetPopUp selectItem:item];
                found = YES;
                isUserPreset = group == user;
            }
        }
    }
    if (!found) {
        // The sliders were moved: say so instead of naming a preset they
        // no longer match
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:kManualName action:NULL keyEquivalent:@""];
        [menu insertItem:item atIndex:0];
        [_presetPopUp selectItem:item];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *make = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Make Preset...", nil) action:NULL keyEquivalent:@""];
    [make setTag:kMakePresetTag];
    [menu addItem:make];
    if (isUserPreset) {
        NSString *title = [NSString stringWithFormat:NSLocalizedString(@"Delete \"%@\"", nil), current.name];
        NSMenuItem *del = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
        [del setTag:kDeletePresetTag];
        [menu addItem:del];
    }
}

- (void)refresh
{
    SLEqualizerPreset *preset = [_playback equalizerPreset];
    [_onCheck setState:[_playback equalizerEnabled] ? NSOnState : NSOffState];
    [_preampSlider setDoubleValue:preset.preamp];
    for (NSSlider *slider in _bandSliders) {
        [slider setDoubleValue:[preset gainOfBand:(NSUInteger)[slider tag]]];
    }
    [self fillPresetPopUp];
}

- (void)toggleOn:(id)sender
{
    [_playback setEqualizerEnabled:[_onCheck state] == NSOnState];
}

- (void)sliderMoved:(id)sender
{
    SLEqualizerPreset *preset = [[_playback equalizerPreset] copy];
    if (sender == _preampSlider) {
        preset.preamp = (float)[_preampSlider doubleValue];
    } else {
        [preset setGain:(float)[sender doubleValue] ofBand:(NSUInteger)[sender tag]];
    }
    preset.name = kManualName;
    [_playback setEqualizerPreset:preset];
    // Moving a slider means wanting to hear it
    if (![_playback equalizerEnabled]) {
        [_playback setEqualizerEnabled:YES];
        [_onCheck setState:NSOnState];
    }
    if (![[_presetPopUp titleOfSelectedItem] isEqual:kManualName]) {
        [self fillPresetPopUp];
    }
}

- (void)presetChosen:(id)sender
{
    NSMenuItem *item = (NSMenuItem *)[_presetPopUp selectedItem];
    SLEqualizerPreset *current = [_playback equalizerPreset];
    if ([item tag] == kMakePresetTag) {
        // A modal window opened while the pop-up still tracks its menu
        // leaves the menu stuck on screen
        [self performSelector:@selector(makePreset:) withObject:nil afterDelay:0];
        [self refresh];
        return;
    } else if ([item tag] == kDeletePresetTag) {
        [_playback deleteUserPresetNamed:current.name];
        SLEqualizerPreset *manual = [current copy];
        manual.name = kManualName;
        [_playback setEqualizerPreset:manual];
    } else if ([item representedObject]) {
        [_playback setEqualizerPreset:[item representedObject]];
    }
    [self refresh];
}

- (void)makePreset:(id)sender
{
    SLEqualizerPreset *current = [_playback equalizerPreset];
    NSString *suggested = [current.name isEqual:kManualName] ? @"" : current.name;
    NSString *name = SLAskForText(_panel, NSLocalizedString(@"Make Preset", nil), NSLocalizedString(@"Name of the new preset:", nil),
                                  NSLocalizedString(@"My Preset", nil), suggested, @"OK");
    if ([name length] > 0 && ![name isEqual:kManualName]) {
        [_playback saveEqualizerPresetNamed:name];
    }
    [self refresh];
}

@end
