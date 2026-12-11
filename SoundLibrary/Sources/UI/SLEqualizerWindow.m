/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLEqualizerWindow.h"
#import "SLEqualizer.h"
#import "SLPlaybackController.h"
#import "SLPrompt.h"

static NSString *const kManualName = @"Manual";
static const NSInteger kMakePresetTag = 1;
static const NSInteger kDeletePresetTag = 2;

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

static NSTextField *smallLabel(NSString *text, NSRect frame, NSTextAlignment alignment)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setAlignment:alignment];
    [label setFont:[NSFont systemFontOfSize:9]];
    return label;
}

- (NSSlider *)verticalSliderAt:(CGFloat)x
{
    NSSlider *slider = [[NSSlider alloc] initWithFrame:NSMakeRect(x, 40, 22, 130)];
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
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 470, 230)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                  | NSUtilityWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:@"Equalizer"];
    [_panel setFloatingPanel:YES];
    [_panel setHidesOnDeactivate:YES];
    [_panel setReleasedWhenClosed:NO];
    [_panel setFrameAutosaveName:@"SoundLibraryEqualizer"];
    NSView *content = [_panel contentView];

    _onCheck = [[NSButton alloc] initWithFrame:NSMakeRect(14, 196, 60, 22)];
    [_onCheck setButtonType:NSSwitchButton];
    [_onCheck setTitle:@"On"];
    [_onCheck setTarget:self];
    [_onCheck setAction:@selector(toggleOn:)];
    [content addSubview:_onCheck];

    _presetPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(250, 194, 206, 24) pullsDown:NO];
    [_presetPopUp setTarget:self];
    [_presetPopUp setAction:@selector(presetChosen:)];
    [content addSubview:_presetPopUp];

    // The dB scale, beside the preamp
    [content addSubview:smallLabel(@"+12 dB", NSMakeRect(6, 160, 40, 12), NSRightTextAlignment)];
    [content addSubview:smallLabel(@"0 dB", NSMakeRect(6, 99, 40, 12), NSRightTextAlignment)];
    [content addSubview:smallLabel(@"-12 dB", NSMakeRect(6, 38, 40, 12), NSRightTextAlignment)];

    _preampSlider = [self verticalSliderAt:54];
    [content addSubview:_preampSlider];
    [content addSubview:smallLabel(@"Preamp", NSMakeRect(40, 20, 50, 14), NSCenterTextAlignment)];

    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(96, 40, 1, 130)];
    [line setBoxType:NSBoxSeparator];
    [content addSubview:line];

    NSArray *names = @[@"32", @"64", @"125", @"250", @"500", @"1K", @"2K", @"4K", @"8K", @"16K"];
    for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
        CGFloat x = 110 + i * 35;
        NSSlider *slider = [self verticalSliderAt:x];
        [slider setTag:(NSInteger)i];
        [content addSubview:slider];
        [_bandSliders addObject:slider];
        [content addSubview:smallLabel(names[i], NSMakeRect(x - 8, 20, 38, 14), NSCenterTextAlignment)];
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
    NSMenuItem *make = [[NSMenuItem alloc] initWithTitle:@"Make Preset..." action:NULL keyEquivalent:@""];
    [make setTag:kMakePresetTag];
    [menu addItem:make];
    if (isUserPreset) {
        NSString *title = [NSString stringWithFormat:@"Delete \"%@\"", current.name];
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
    NSString *name = SLAskForText(_panel, @"Make Preset", @"Name of the new preset:",
                                  @"My Preset", suggested, @"OK");
    if ([name length] > 0 && ![name isEqual:kManualName]) {
        [_playback saveEqualizerPresetNamed:name];
    }
    [self refresh];
}

@end
