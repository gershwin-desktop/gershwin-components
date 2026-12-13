/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ColorAssistantPages.h"
#import "GSAssistantFramework.h"
#import "ColorAssistantDelegate.h"

#include <X11/Xlib.h>
#include <X11/extensions/Xrandr.h>

/* Every page is laid out for the width the assistant card gives it; a wider
 * page would be cut off at the card's right edge. */
static const CGFloat CAPageWidth = 378.0;
// Right-aligned row labels, then an 8 point gap before the control. The
// labels are 80 points wide, or as wide as the longest translated one.
static CGFloat CARowLabelWidth(void)
{
    static CGFloat width = 0;

    if (width == 0) {
        NSDictionary *attributes = @{NSFontAttributeName: [NSFont systemFontOfSize:13]};
        NSArray *keys = @[@"Display:", @"Shadows:", @"Midtones:", @"Highlights:", @"Name:"];

        width = 80.0;
        for (NSString *key in keys) {
            NSString *label = [[NSBundle mainBundle] localizedStringForKey:key value:key table:nil];
            width = MAX(width, ceil([label sizeWithAttributes:attributes].width) + 4.0);
        }
    }
    return width;
}
#define CALabelWidth CARowLabelWidth()
#define CAControlX (CARowLabelWidth() + 8.0)
// Slider readouts sit flush with the right edge of the page
static const CGFloat CAReadoutWidth = 80.0;
// Preset buttons: standard push-button height, minimum width and spacing
static const CGFloat CAButtonHeight = 20.0;
static const CGFloat CAPresetWidth = 100.0;
static const CGFloat CAButtonGap = 12.0;

#pragma mark - Forward Declarations

@interface GammaController : NSObject
- (BOOL)selectDisplay:(NSString *)outputName;
- (void)applyGamma:(double)gamma whitePoint:(double)wp;
- (void)applyToneWithShadows:(double)s midtones:(double)m highlights:(double)h;
- (void)reset;
@end

@interface GammaPatternView : NSView
@end

#pragma mark - CADisplayPage

@interface CADisplayPage ()
{
    NSView *_pageView;
    NSPopUpButton *_popup;
    NSTextField *_infoLabel;
    NSMutableArray *_displayNames;
    NSMutableArray *_displayModes;
}
@end

@implementation CADisplayPage

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Select Display", nil);
        self.stepDescription = NSLocalizedString(@"This assistant adjusts your display so that colors look right: "
                               @"its contrast (gamma), its white point and, if you like, "
                               @"its shadows, midtones and highlights. Choose the display to adjust.", nil);
        _displayNames = [[NSMutableArray alloc] init];
        _displayModes = [[NSMutableArray alloc] init];
    }
    return self;
}

- (NSView *)stepView
{
    if (!_pageView) {
        _pageView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, CAPageWidth, 72)];

        NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 32, CALabelWidth, 20)];
        [label setStringValue:NSLocalizedString(@"Display:", nil)];
        [label setBezeled:NO];
        [label setDrawsBackground:NO];
        [label setEditable:NO];
        [label setSelectable:NO];
        [label setAlignment:NSRightTextAlignment];
        [label setFont:[NSFont systemFontOfSize:13]];
        [_pageView addSubview:label];

        _popup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(CAControlX, 30, 240, 24)];
        [_popup setTarget:self];
        [_popup setAction:@selector(displaySelected:)];
        [_pageView addSubview:_popup];

        _infoLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(CAControlX, 4, CAPageWidth - CAControlX, 20)];
        [_infoLabel setStringValue:@""];
        [_infoLabel setBezeled:NO];
        [_infoLabel setDrawsBackground:NO];
        [_infoLabel setEditable:NO];
        [_infoLabel setSelectable:NO];
        [_infoLabel setFont:[NSFont systemFontOfSize:11]];
        [_infoLabel setTextColor:[NSColor colorWithCalibratedWhite:0.4 alpha:1.0]];
        [_pageView addSubview:_infoLabel];
    }
    return _pageView;
}

- (void)stepWillAppear
{
    [_displayNames removeAllObjects];
    [_displayModes removeAllObjects];
    [_popup removeAllItems];

    Display *dpy = XOpenDisplay(NULL);
    if (dpy) {
        Window root = RootWindow(dpy, DefaultScreen(dpy));
        XRRScreenResources *res = XRRGetScreenResources(dpy, root);
        if (res) {
            for (int i = 0; i < res->noutput; i++) {
                XRROutputInfo *info = XRRGetOutputInfo(dpy, res, res->outputs[i]);
                if (info) {
                    NSString *name = [NSString stringWithUTF8String:info->name];
                    if (info->connection != RR_Disconnected) {
                        if (info->crtc) {
                            [_displayNames addObject:name];
                            XRRCrtcInfo *crtcInfo = XRRGetCrtcInfo(dpy, res, info->crtc);
                            if (crtcInfo) {
                                NSString *modeStr = [NSString stringWithFormat:@"%dx%d",
                                                              crtcInfo->width, crtcInfo->height];
                                [_displayModes addObject:modeStr];
                                XRRFreeCrtcInfo(crtcInfo);
                            } else {
                                [_displayModes addObject:NSLocalizedString(@"Unknown", nil)];
                            }
                        } else {
                            [_displayNames addObject:name];
                            [_displayModes addObject:NSLocalizedString(@"Inactive", nil)];
                        }
                    }
                    XRRFreeOutputInfo(info);
                }
            }
            XRRFreeScreenResources(res);
        }
        XCloseDisplay(dpy);
    }

    if ([_displayNames count] > 0) {
        for (NSString *name in _displayNames) {
            [_popup addItemWithTitle:name];
        }
        ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
        NSString *saved = [del selectedDisplay];
        if (saved) {
            NSInteger idx = [_displayNames indexOfObject:saved];
            if (idx != NSNotFound) {
                [_popup selectItemAtIndex:idx];
            }
        }
        [self displaySelected:nil];
        [_popup setEnabled:YES];
    } else {
        [_popup addItemWithTitle:NSLocalizedString(@"No displays found", nil)];
        [_popup setEnabled:NO];
    }

    [self.assistantWindow updateNavigationButtons];
}

- (void)displaySelected:(id)sender
{
    NSInteger idx = [_popup indexOfSelectedItem];
    if (idx >= 0 && idx < (NSInteger)[_displayNames count]) {
        NSString *name = _displayNames[idx];
        NSString *mode = _displayModes[idx];
        ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
        [del updateSelectedDisplay:name];
        [del.gammaCtrl selectDisplay:name];
        [_infoLabel setStringValue:mode];
    }
    [self.assistantWindow updateNavigationButtons];
}

- (BOOL)canContinue
{
    return ([_displayNames count] > 0 &&
            [_popup indexOfSelectedItem] >= 0 &&
            [_popup indexOfSelectedItem] < (NSInteger)[_displayNames count]);
}

@end

#pragma mark - CAWhitePointPage

@interface CAWhitePointPage ()
{
    NSView *_pageView;
    NSSlider *_slider;
    NSTextField *_readout;
    double _currentWP;
}
@end

@implementation CAWhitePointPage

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Set White Point", nil);
        self.stepDescription = NSLocalizedString(@"Adjust the white point (color temperature) of your display.", nil);
        _currentWP = 6500.0;
    }
    return self;
}

- (NSView *)stepView
{
    if (!_pageView) {
        _pageView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, CAPageWidth, 124)];

        NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 88, CAPageWidth - CAReadoutWidth, 20)];
        [label setStringValue:NSLocalizedString(@"White Point (Color Temperature):", nil)];
        [label setBezeled:NO];
        [label setDrawsBackground:NO];
        [label setEditable:NO];
        [label setSelectable:NO];
        [label setFont:[NSFont systemFontOfSize:13]];
        [_pageView addSubview:label];

        _readout = [[NSTextField alloc] initWithFrame:NSMakeRect(CAPageWidth - CAReadoutWidth, 88, CAReadoutWidth, 20)];
        [_readout setStringValue:@"6500 K"];
        [_readout setBezeled:NO];
        [_readout setDrawsBackground:NO];
        [_readout setEditable:NO];
        [_readout setSelectable:NO];
        [_readout setFont:[NSFont boldSystemFontOfSize:13]];
        [_readout setAlignment:NSRightTextAlignment];
        [_pageView addSubview:_readout];

        _slider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 56, CAPageWidth, 30)];
        [_slider setMinValue:5000];
        [_slider setMaxValue:7500];
        [_slider setDoubleValue:6500];
        [_slider setTarget:self];
        [_slider setAction:@selector(whitePointChanged:)];
        [_slider setNumberOfTickMarks:6];
        [_slider setAllowsTickMarkValuesOnly:NO];
        [_slider setContinuous:YES];
        [_pageView addSubview:_slider];

        NSArray *presets = @[
            @{@"title": @"D50", @"value": @5000},
            @{@"title": @"D65", @"value": @6500},
            @{@"title": NSLocalizedString(@"Native", nil), @"value": @0},
        ];
        CGFloat bx = 0;
        for (NSDictionary *preset in presets) {
            NSButton *btn = [[NSButton alloc] initWithFrame:NSMakeRect(bx, 20, CAPresetWidth, CAButtonHeight)];
            [btn setTitle:preset[@"title"]];
            [btn setButtonType:NSMomentaryPushInButton];
            [btn setBezelStyle:NSRoundedBezelStyle];
            [btn setTarget:self];
            [btn setAction:@selector(presetClicked:)];
            [btn setTag:[preset[@"value"] integerValue]];
            [_pageView addSubview:btn];
            bx += CAPresetWidth + CAButtonGap;
        }
    }
    return _pageView;
}

- (void)stepWillAppear
{
    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    _currentWP = [del whitePoint];
    if (_currentWP < 5000) _currentWP = 6500;
    [_slider setDoubleValue:_currentWP];
    [_readout setStringValue:[NSString stringWithFormat:@"%.0f K", _currentWP]];
    double gamma = [del gammaValue];
    if (gamma < 0.1) gamma = 2.2;
    [del.gammaCtrl selectDisplay:[del selectedDisplay]];
    [del.gammaCtrl applyGamma:gamma whitePoint:_currentWP];
}

- (void)whitePointChanged:(id)sender
{
    _currentWP = [_slider doubleValue];
    [_readout setStringValue:[NSString stringWithFormat:@"%.0f K", _currentWP]];

    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    [del setWhitePoint:_currentWP];
    [del.gammaCtrl applyGamma:[del gammaValue] whitePoint:_currentWP];
}

- (void)presetClicked:(id)sender
{
    NSInteger tag = [sender tag];
    double wp;
    if (tag == 0) {
        ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
        [del.gammaCtrl selectDisplay:[del selectedDisplay]];
        wp = 6500;
    } else {
        wp = (double)tag;
    }
    [_slider setDoubleValue:wp];
    [self whitePointChanged:nil];
}

- (double)whitePoint
{
    return _currentWP;
}

- (void)setWhitePoint:(double)wp
{
    _currentWP = wp;
}

- (BOOL)canContinue
{
    return YES;
}

@end

#pragma mark - CAGammaPage

@interface CAGammaPage ()
{
    NSView *_pageView;
    NSSlider *_slider;
    NSTextField *_readout;
    double _currentGamma;
}
@end

@implementation CAGammaPage

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Set Gamma", nil);
        self.stepDescription = NSLocalizedString(@"Adjust the gamma (mid-tone contrast) of your display.", nil);
        _currentGamma = 2.2;
    }
    return self;
}

- (NSView *)stepView
{
    if (!_pageView) {
        _pageView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, CAPageWidth, 220)];

        // Gamma reference pattern
        GammaPatternView *pattern = [[GammaPatternView alloc] initWithFrame:NSMakeRect(floor((CAPageWidth - 360) / 2), 128, 360, 80)];
        [_pageView addSubview:pattern];

        NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 88, CAPageWidth - CAReadoutWidth, 20)];
        [label setStringValue:NSLocalizedString(@"Gamma:", nil)];
        [label setBezeled:NO];
        [label setDrawsBackground:NO];
        [label setEditable:NO];
        [label setSelectable:NO];
        [label setFont:[NSFont systemFontOfSize:13]];
        [_pageView addSubview:label];

        _readout = [[NSTextField alloc] initWithFrame:NSMakeRect(CAPageWidth - CAReadoutWidth, 88, CAReadoutWidth, 20)];
        [_readout setStringValue:@"2.2"];
        [_readout setBezeled:NO];
        [_readout setDrawsBackground:NO];
        [_readout setEditable:NO];
        [_readout setSelectable:NO];
        [_readout setFont:[NSFont boldSystemFontOfSize:13]];
        [_readout setAlignment:NSRightTextAlignment];
        [_pageView addSubview:_readout];

        _slider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 56, CAPageWidth, 30)];
        [_slider setMinValue:1.0];
        [_slider setMaxValue:2.6];
        [_slider setDoubleValue:2.2];
        [_slider setTarget:self];
        [_slider setAction:@selector(gammaChanged:)];
        [_slider setNumberOfTickMarks:9];
        [_slider setAllowsTickMarkValuesOnly:NO];
        [_slider setContinuous:YES];
        [_pageView addSubview:_slider];

        NSArray *presets = @[
            @{@"title": @"1.8", @"value": @1.8},
            @{@"title": @"2.2", @"value": @2.2},
            @{@"title": NSLocalizedString(@"Native", nil), @"value": @0},
        ];
        CGFloat bx = 0;
        for (NSDictionary *preset in presets) {
            NSButton *btn = [[NSButton alloc] initWithFrame:NSMakeRect(bx, 20, CAPresetWidth, CAButtonHeight)];
            [btn setTitle:preset[@"title"]];
            [btn setButtonType:NSMomentaryPushInButton];
            [btn setBezelStyle:NSRoundedBezelStyle];
            [btn setTarget:self];
            [btn setAction:@selector(presetClicked:)];
            [btn setTag:(NSInteger)([preset[@"value"] doubleValue] * 10)];
            [_pageView addSubview:btn];
            bx += CAPresetWidth + CAButtonGap;
        }
    }
    return _pageView;
}

- (void)stepWillAppear
{
    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    _currentGamma = [del gammaValue];
    if (_currentGamma < 0.1) _currentGamma = 2.2;
    [_slider setDoubleValue:_currentGamma];
    [_readout setStringValue:[NSString stringWithFormat:@"%.1f", _currentGamma]];

    [del.gammaCtrl selectDisplay:[del selectedDisplay]];
    [del.gammaCtrl applyGamma:_currentGamma whitePoint:[del whitePoint]];
}

- (void)gammaChanged:(id)sender
{
    _currentGamma = [_slider doubleValue];
    [_readout setStringValue:[NSString stringWithFormat:@"%.1f", _currentGamma]];

    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    [del setGammaValue:_currentGamma];
    [del.gammaCtrl applyGamma:_currentGamma whitePoint:[del whitePoint]];
}

- (void)presetClicked:(id)sender
{
    NSInteger rawTag = [sender tag];
    double g;
    if (rawTag == 0) {
        g = 2.2;
    } else {
        g = (double)rawTag / 10.0;
    }
    [_slider setDoubleValue:g];
    [self gammaChanged:nil];
}

- (double)gammaValue
{
    return _currentGamma;
}

- (void)setGammaValue:(double)g
{
    _currentGamma = g;
}

- (BOOL)canContinue
{
    return YES;
}

@end

#pragma mark - CAResponsePage

@interface CAResponsePage ()
{
    NSView *_pageView;
    NSButton *_toggle;
    NSSlider *_shadowSlider;
    NSSlider *_midSlider;
    NSSlider *_highlightSlider;
    NSTextField *_shadowLabel;
    NSTextField *_midLabel;
    NSTextField *_highlightLabel;
    BOOL _enabled;
}
@end

@implementation CAResponsePage

@synthesize advancedEnabled = _enabled;

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Native Response", nil);
        self.stepDescription = NSLocalizedString(@"Fine-tune the tone response curve (advanced).", nil);
        _enabled = NO;
    }
    return self;
}

- (NSView *)stepView
{
    if (!_pageView) {
        _pageView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, CAPageWidth, 180)];

        _toggle = [[NSButton alloc] initWithFrame:NSMakeRect(0, 150, CAPageWidth, 24)];
        [_toggle setTitle:NSLocalizedString(@"Enable advanced tone response adjustment", nil)];
        [_toggle setButtonType:NSSwitchButton];
        [_toggle setTarget:self];
        [_toggle setAction:@selector(toggleChanged:)];
        [_pageView addSubview:_toggle];

        _shadowLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 115, CALabelWidth, 20)];
        [_shadowLabel setAlignment:NSRightTextAlignment];
        [_shadowLabel setStringValue:NSLocalizedString(@"Shadows:", nil)];
        [_shadowLabel setBezeled:NO];
        [_shadowLabel setDrawsBackground:NO];
        [_shadowLabel setEditable:NO];
        [_shadowLabel setSelectable:NO];
        [_shadowLabel setFont:[NSFont systemFontOfSize:11]];
        [_pageView addSubview:_shadowLabel];

        _shadowSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(CAControlX, 115, CAPageWidth - CAControlX, 20)];
        [_shadowSlider setMinValue:0.5];
        [_shadowSlider setMaxValue:1.5];
        [_shadowSlider setDoubleValue:1.0];
        [_shadowSlider setTarget:self];
        [_shadowSlider setAction:@selector(responseChanged:)];
        [_shadowSlider setContinuous:YES];
        [_shadowSlider setEnabled:NO];
        [_pageView addSubview:_shadowSlider];

        _midLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 85, CALabelWidth, 20)];
        [_midLabel setAlignment:NSRightTextAlignment];
        [_midLabel setStringValue:NSLocalizedString(@"Midtones:", nil)];
        [_midLabel setBezeled:NO];
        [_midLabel setDrawsBackground:NO];
        [_midLabel setEditable:NO];
        [_midLabel setSelectable:NO];
        [_midLabel setFont:[NSFont systemFontOfSize:11]];
        [_pageView addSubview:_midLabel];

        _midSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(CAControlX, 85, CAPageWidth - CAControlX, 20)];
        [_midSlider setMinValue:0.5];
        [_midSlider setMaxValue:1.5];
        [_midSlider setDoubleValue:1.0];
        [_midSlider setTarget:self];
        [_midSlider setAction:@selector(responseChanged:)];
        [_midSlider setContinuous:YES];
        [_midSlider setEnabled:NO];
        [_pageView addSubview:_midSlider];

        _highlightLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 55, CALabelWidth, 20)];
        [_highlightLabel setAlignment:NSRightTextAlignment];
        [_highlightLabel setStringValue:NSLocalizedString(@"Highlights:", nil)];
        [_highlightLabel setBezeled:NO];
        [_highlightLabel setDrawsBackground:NO];
        [_highlightLabel setEditable:NO];
        [_highlightLabel setSelectable:NO];
        [_highlightLabel setFont:[NSFont systemFontOfSize:11]];
        [_pageView addSubview:_highlightLabel];

        _highlightSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(CAControlX, 55, CAPageWidth - CAControlX, 20)];
        [_highlightSlider setMinValue:0.5];
        [_highlightSlider setMaxValue:1.5];
        [_highlightSlider setDoubleValue:1.0];
        [_highlightSlider setTarget:self];
        [_highlightSlider setAction:@selector(responseChanged:)];
        [_highlightSlider setContinuous:YES];
        [_highlightSlider setEnabled:NO];
        [_pageView addSubview:_highlightSlider];
    }
    return _pageView;
}

- (void)stepWillAppear
{
    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    _enabled = [del advancedEnabled];
    [_toggle setState:_enabled ? NSOnState : NSOffState];
    [self updateSliderState];

    [_shadowSlider setDoubleValue:[del shadows]];
    [_midSlider setDoubleValue:[del midtones]];
    [_highlightSlider setDoubleValue:[del highlights]];

    if (_enabled && [del selectedDisplay]) {
        [del.gammaCtrl selectDisplay:[del selectedDisplay]];
        [del.gammaCtrl applyToneWithShadows:[del shadows]
                                   midtones:[del midtones]
                                 highlights:[del highlights]];
    }
}

- (void)toggleChanged:(id)sender
{
    _enabled = ([_toggle state] == NSOnState);
    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    [del setAdvancedEnabled:_enabled];
    [self updateSliderState];

    if (!_enabled) {
        [del.gammaCtrl reset];
    } else if ([del selectedDisplay]) {
        [del.gammaCtrl selectDisplay:[del selectedDisplay]];
        [del.gammaCtrl applyGamma:[del gammaValue] whitePoint:[del whitePoint]];
    }
}

- (void)updateSliderState
{
    [_shadowSlider setEnabled:_enabled];
    [_midSlider setEnabled:_enabled];
    [_highlightSlider setEnabled:_enabled];
    [_shadowLabel setTextColor:_enabled ? [NSColor blackColor] : [NSColor grayColor]];
    [_midLabel setTextColor:_enabled ? [NSColor blackColor] : [NSColor grayColor]];
    [_highlightLabel setTextColor:_enabled ? [NSColor blackColor] : [NSColor grayColor]];
}

- (void)responseChanged:(id)sender
{
    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];
    double s = [_shadowSlider doubleValue];
    double m = [_midSlider doubleValue];
    double h = [_highlightSlider doubleValue];
    [del setShadows:s];
    [del setMidtones:m];
    [del setHighlights:h];
    [del.gammaCtrl applyToneWithShadows:s midtones:m highlights:h];
}

- (void)setWhitePoint:(double)wp gamma:(double)g
{
}

- (BOOL)canContinue
{
    return YES;
}

@end

#pragma mark - CASavePage

@interface CASavePage ()
{
    NSView *_pageView;
    NSTextField *_nameField;
    NSTextField *_summaryLabel;
    NSButton *_allUsersCheck;
    NSString *_savedName;
}
@end

@implementation CASavePage

@synthesize forAllUsers = _forAllUsers;

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Name and Save", nil);
        self.stepDescription = NSLocalizedString(@"Name your profile and save it to the system.", nil);
        _forAllUsers = NO;
    }
    return self;
}

- (NSString *)continueButtonTitle
{
    return NSLocalizedString(@"Save", nil);
}

- (NSView *)stepView
{
    if (!_pageView) {
        _pageView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, CAPageWidth, 180)];

        NSTextField *nameLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 150, CALabelWidth, 20)];
        [nameLabel setAlignment:NSRightTextAlignment];
        [nameLabel setStringValue:NSLocalizedString(@"Name:", nil)];
        [nameLabel setBezeled:NO];
        [nameLabel setDrawsBackground:NO];
        [nameLabel setEditable:NO];
        [nameLabel setSelectable:NO];
        [nameLabel setFont:[NSFont systemFontOfSize:13]];
        [_pageView addSubview:nameLabel];

        _nameField = [[NSTextField alloc] initWithFrame:NSMakeRect(CAControlX, 149, CAPageWidth - CAControlX, 22)];
        [_nameField setFont:[NSFont systemFontOfSize:13]];
        _savedName = nil;
        [_pageView addSubview:_nameField];

        _summaryLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 30, CAPageWidth, 100)];
        [_summaryLabel setStringValue:@""];
        [_summaryLabel setBezeled:NO];
        [_summaryLabel setDrawsBackground:NO];
        [_summaryLabel setEditable:NO];
        [_summaryLabel setSelectable:NO];
        [_summaryLabel setFont:[NSFont systemFontOfSize:12]];
        [_summaryLabel setTextColor:[NSColor colorWithCalibratedWhite:0.3 alpha:1.0]];
        [[_summaryLabel cell] setWraps:YES];
        [[_summaryLabel cell] setScrollable:NO];
        [_pageView addSubview:_summaryLabel];

        _allUsersCheck = [[NSButton alloc] initWithFrame:NSMakeRect(0, 5, CAPageWidth, 24)];
        [_allUsersCheck setTitle:NSLocalizedString(@"Make available to all users", nil)];
        [_allUsersCheck setButtonType:NSSwitchButton];
        [_allUsersCheck setTarget:self];
        [_allUsersCheck setAction:@selector(allUsersChanged:)];
        [_pageView addSubview:_allUsersCheck];
    }
    return _pageView;
}

- (void)stepWillAppear
{
    ColorAssistantDelegate *del = (ColorAssistantDelegate *)[self.assistantWindow delegate];

    if (!_savedName) {
        NSString *displayName = [del selectedDisplay];
        if ([displayName length] > 0) {
            _savedName = [NSString stringWithFormat:NSLocalizedString(@"%@ – Calibrated", nil), displayName];
        } else {
            _savedName = NSLocalizedString(@"Display – Calibrated", nil);
        }
    }
    [_nameField setStringValue:_savedName];

    NSString *wpStr = [NSString stringWithFormat:NSLocalizedString(@"White Point: %.0f K", nil), [del whitePoint]];
    NSString *gammaStr = [NSString stringWithFormat:NSLocalizedString(@"Gamma: %.1f", nil), [del gammaValue]];
    NSString *responseStr = @"";
    if ([del advancedEnabled]) {
        responseStr = [NSString stringWithFormat:NSLocalizedString(@"\nResponse: Shadows %.1f, Midtones %.1f, Highlights %.1f", nil),
                        [del shadows], [del midtones], [del highlights]];
    }
    [_summaryLabel setStringValue:[NSString stringWithFormat:@"%@\n%@%@", wpStr, gammaStr, responseStr]];

    [_allUsersCheck setState:_forAllUsers ? NSOnState : NSOffState];

    [del.gammaCtrl reset];
}

- (void)allUsersChanged:(id)sender
{
    _forAllUsers = ([_allUsersCheck state] == NSOnState);
}

- (NSString *)profileName
{
    NSString *text = [_nameField stringValue];
    if ([text length] > 0) {
        _savedName = text;
    }
    return _savedName;
}

- (void)setWhitePoint:(double)wp gamma:(double)g
{
}

- (BOOL)canContinue
{
    return ([[_nameField stringValue] length] > 0);
}

@end

#pragma mark - GammaPatternView

@implementation GammaPatternView

/*
 * Gamma reference pattern:
 *
 * Left half:   solid 50% grey  (pixel value 0.5)
 * Right half:  alternating 1px black (0.0) and white (1.0) lines
 *
 * Signal chain with our LUT (gamma = g_lut) and native display gamma (≈2.2):
 *   Grey:  pixel 0.5 → LUT 0.5^(1/g_lut) → display 0.5^(2.2/g_lut)
 *   Stripes: white=1 → LUT 1^(1/g_lut)=1 → display 1
 *            black=0 → LUT 0^(1/g_lut)=0 → display 0
 *            average luminance = 0.5  (independent of g_lut)
 *
 * Match condition:  0.5^(2.2/g_lut) = 0.5  →  g_lut = 2.2
 *
 * At g_lut = 2.2: both halves match.
 * At g_lut > 2.2: grey appears brighter (user should lower gamma).
 * At g_lut < 2.2: grey appears darker  (user should raise gamma).
 */

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect bounds = self.bounds;
    if (NSWidth(bounds) < 2 || NSHeight(bounds) < 2) return;
    CGFloat midX = floor(NSWidth(bounds) / 2);

    // Left half: solid 50% grey - at correct gamma (2.2), matches the stripes
    [[NSColor colorWithCalibratedWhite:0.5 alpha:1.0] set];
    NSRectFill(NSMakeRect(0, 0, midX, NSHeight(bounds)));

    // Right half: alternating 1px black and white vertical lines
    // Average luminance = 0.5 regardless of gamma, making it a stable reference
    for (int x = 0; x < (int)(NSWidth(bounds) - midX); x++) {
        if ((x & 1) == 0) {
            [[NSColor whiteColor] set];
        } else {
            [[NSColor blackColor] set];
        }
        NSRectFill(NSMakeRect(midX + x, 0, 1, NSHeight(bounds)));
    }

    // Border
    [[NSColor darkGrayColor] set];
    NSFrameRect(bounds);
}

@end
