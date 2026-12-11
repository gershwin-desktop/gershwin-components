/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideshowPanel.h"
#import "PLSlideshowSettings.h"
#import "PLFormat.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kWidth = 470;
static const CGFloat kLabelWidth = 100;
static const CGFloat kPopUpWidth = 180;
static const CGFloat kSmallPopUpWidth = 120;

/// The choices offered, in seconds; the Preferences offer the same.
static const double kSeconds[] = {2, 3, 5, 8, 10};
static const double kTransitionSeconds[] = {0.5, 1, 1.5, 2, 3};

static NSInteger indexOfClosest(const double *values, NSUInteger count, double value)
{
    NSInteger best = 0;
    for (NSUInteger i = 1; i < count; i++) {
        if (fabs(values[i] - value) < fabs(values[best] - value)) {
            best = (NSInteger)i;
        }
    }
    return best;
}

static NSString *secondsTitle(double seconds)
{
    if (seconds == 1) {
        return @"1 second";
    }
    return [NSString stringWithFormat:@"%g seconds", seconds];
}

@implementation PLSlideshowPanel {
    PLSlideshowSettings *_settings;
    NSPanel *_panel;
    NSPopUpButton *_secondsPopUp;
    NSPopUpButton *_transitionPopUp;
    NSPopUpButton *_transitionSecondsPopUp;
    NSButton *_panZoomCheck;
    NSPopUpButton *_amountPopUp;
    NSButton *_shuffleCheck;
    NSButton *_repeatCheck;
}

+ (PLSlideshowSettings *)runForCount:(NSUInteger)count over:(NSWindow *)window
{
    PLSlideshowPanel *panel = [[PLSlideshowPanel alloc] init];
    return [panel runForCount:count over:window];
}

- (PLSlideshowSettings *)runForCount:(NSUInteger)count over:(NSWindow *)window
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    _settings = [PLSlideshowSettings settingsFromDefaults:d];
    [self buildForCount:count];
    [self refresh];
    NSRect parent = window ? [window frame] : [[NSScreen mainScreen] visibleFrame];
    [_panel setFrameOrigin:NSMakePoint(NSMidX(parent) - kWidth / 2,
                                       NSMaxY(parent) - METRICS_ICON_SIDE - NSHeight([_panel frame]))];
    NSInteger answer = [NSApp runModalForWindow:_panel];
    [_panel orderOut:nil];
    if (answer != NSModalResponseOK) {
        return nil;
    }
    [self take];
    [_settings saveToDefaults:d];
    return _settings;
}

- (void)buildForCount:(NSUInteger)count
{
    PLFormView *v = [[PLFormView alloc] initWithWidth:kWidth margin:METRICS_CONTENT_SIDE_MARGIN];
    v.y = METRICS_CONTENT_TOP_MARGIN;
    v.labelWidth = kLabelWidth;
    CGFloat controlX = kLabelWidth + METRICS_SPACE_8;
    NSTextField *heading = PLMakeLabel([NSString stringWithFormat:@"Play a slideshow of %@", PLPhotoCount(count)],
                                       METRICS_FONT_SYSTEM_BOLD_13);
    [v addView:heading x:0];
    [v addSpace:METRICS_SPACE_16];

    NSMutableArray *titles = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(kSeconds) / sizeof(kSeconds[0]); i++) {
        [titles addObject:[secondsTitle(kSeconds[i]) stringByAppendingString:@" per photo"]];
    }
    _secondsPopUp = PLMakePopUp(titles, kPopUpWidth, self, @selector(changed:));
    [v addLabel:@"Show each:" controls:@[_secondsPopUp]];
    [v addSpace:METRICS_SPACE_8];

    _transitionPopUp = PLMakePopUp(@[@"Dissolve", @"Fade through black"], kPopUpWidth, self, @selector(changed:));
    titles = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(kTransitionSeconds) / sizeof(kTransitionSeconds[0]); i++) {
        [titles addObject:secondsTitle(kTransitionSeconds[i])];
    }
    _transitionSecondsPopUp = PLMakePopUp(titles, kSmallPopUpWidth, self, @selector(changed:));
    [v addLabel:@"Transition:" controls:@[_transitionPopUp, _transitionSecondsPopUp]];
    [v addSpace:METRICS_SPACE_16];

    _panZoomCheck = PLMakeCheckbox(@"Pan and zoom", self, @selector(changed:));
    _amountPopUp = PLMakePopUp(@[@"Subtle", @"Medium", @"Strong"], kSmallPopUpWidth, self, @selector(changed:));
    [v addLabel:@"Motion:" controls:@[_panZoomCheck, _amountPopUp]];
    [v addNote:@"Each photo slowly pans and zooms (the Ken Burns effect)." x:controlX];
    [v addSpace:METRICS_SPACE_16];

    _shuffleCheck = PLMakeCheckbox(@"Shuffle photos", self, @selector(changed:));
    [v addLabel:@"Order:" controls:@[_shuffleCheck]];
    [v addSpace:METRICS_RADIO_BUTTON_LINE_SPACING - METRICS_RADIO_BUTTON_SIZE];
    _repeatCheck = PLMakeCheckbox(@"Repeat", self, @selector(changed:));
    [v addView:_repeatCheck x:controlX];
    [v addSpace:METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN
               - METRICS_CONTENT_SIDE_MARGIN];
    CGFloat height = [v finish];

    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, height) styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:@"Slideshow"];
    [_panel setContentView:v];
    NSButton *cancel = PLMakePushButton(@"Cancel", self, @selector(end:));
    [cancel setTag:NSModalResponseCancel];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *play = PLMakePushButton(@"Play", self, @selector(end:));
    [play setTag:NSModalResponseOK];
    [play setKeyEquivalent:@"\r"];
    // The form is flipped; the buttons go in a plain view along its bottom
    CGFloat strip = METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN + METRICS_SPACE_8;
    NSView *buttons = [[NSView alloc] initWithFrame:NSMakeRect(0, height - strip, kWidth, strip)];
    [buttons addSubview:cancel];
    [buttons addSubview:play];
    PLPlaceButtonsAtLowerRight(@[cancel, play], kWidth);
    [v addSubview:buttons];
}

- (void)refresh
{
    [_secondsPopUp selectItemAtIndex:indexOfClosest(kSeconds, sizeof(kSeconds) / sizeof(kSeconds[0]),
                                                    _settings.secondsPerPhoto)];
    [_transitionPopUp selectItemAtIndex:_settings.transition == PLSlideTransitionFadeThroughBlack ? 1 : 0];
    [_transitionSecondsPopUp selectItemAtIndex:indexOfClosest(kTransitionSeconds,
                                                              sizeof(kTransitionSeconds) / sizeof(kTransitionSeconds[0]),
                                                              _settings.transitionSeconds)];
    [_panZoomCheck setState:_settings.panAndZoom ? NSOnState : NSOffState];
    [_amountPopUp selectItemAtIndex:_settings.panZoomAmount];
    [_amountPopUp setEnabled:_settings.panAndZoom];
    [_shuffleCheck setState:_settings.shuffle ? NSOnState : NSOffState];
    [_repeatCheck setState:_settings.repeat ? NSOnState : NSOffState];
}

/// The settings as the controls show them.
- (void)take
{
    NSInteger seconds = MAX(0, [_secondsPopUp indexOfSelectedItem]);
    _settings.secondsPerPhoto = kSeconds[seconds];
    _settings.transition = [_transitionPopUp indexOfSelectedItem] == 1 ? PLSlideTransitionFadeThroughBlack
                                                                        : PLSlideTransitionDissolve;
    _settings.transitionSeconds = kTransitionSeconds[MAX(0, [_transitionSecondsPopUp indexOfSelectedItem])];
    _settings.panAndZoom = [_panZoomCheck state] == NSOnState;
    _settings.panZoomAmount = (PLPanZoomAmount)MAX(0, [_amountPopUp indexOfSelectedItem]);
    _settings.shuffle = [_shuffleCheck state] == NSOnState;
    _settings.repeat = [_repeatCheck state] == NSOnState;
}

- (void)changed:(id)sender
{
    [self take];
    [self refresh];
}

- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}

@end
