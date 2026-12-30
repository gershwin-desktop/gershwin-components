/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "ColorController.h"
#import "DisplayManager.h"
#import "ProfileParser.h"
#import "ProfileApplier.h"
#import "AppearanceMetrics.h"

/* The tab resizes the view to its own content area,
   so every row keeps its distance from the top edge and the buttons keep
   theirs from the bottom edge. */
static const CGFloat kColorPaneWidth = 500.0;
static const CGFloat kColorPaneHeight = 340.0;
/* The labels get more where a language needs it. */
static const CGFloat kColorLabelMinWidth = 120.0;

@implementation ColorController

+ (NSString *)tabTitle
{
    return PPLocalizedString(@"Color");
}

+ (BOOL)isCompatible
{
    DisplayManager *mgr = [[DisplayManager alloc] init];
    BOOL avail = [mgr isAvailable];
    [mgr release];
    return avail;
}

+ (NSString *)compatibilityReason
{
    return PPLocalizedString(@"X11 RANDR extension is required for display color management");
}

- (id)init
{
    self = [super init];
    if (self) {
        _displayManager = [[DisplayManager alloc] init];
        _profileParser = [[ProfileParser alloc] init];
        _profileApplier = [[ProfileApplier alloc] init];
        _profilePaths = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_mainView release];
    [_displayManager release];
    [_profileParser release];
    [_profileApplier release];
    [_displayPopup release];
    [_profileNameField release];
    [_deviceClassField release];
    [_copyrightField release];
    [_vcgtField release];
    [_selectProfileButton release];
    [_applyButton release];
    [_revertButton release];
    [_calibrateButton release];
    [_selectedDisplayName release];
    [_selectedProfilePath release];
    [_profilePaths release];
    [super dealloc];
}

/* The column all labels share, wide enough for the longest of them. */
- (CGFloat)widthOfLabels:(NSArray *)titles
{
    CGFloat width = kColorLabelMinWidth;
    NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell:@""];
    [cell setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    for (NSString *title in titles) {
        [cell setStringValue:title];
        width = MAX(width, ceil([cell cellSize].width));
    }
    [cell release];
    return width;
}

- (NSTextField *)addLabel:(NSString *)title atY:(CGFloat)y
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, _labelWidth,
                   METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [label setStringValue:title];
    [label setAlignment:NSRightTextAlignment];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [label setAutoresizingMask:NSViewMinYMargin];
    [_mainView addSubview:label];
    [label release];
    return label;
}

/* Returns a retained field; the pane keeps it to show profile details. */
- (NSTextField *)newValueFieldAtY:(CGFloat)y
{
    CGFloat x = METRICS_CONTENT_SIDE_MARGIN + _labelWidth + METRICS_SPACE_8;
    NSTextField *field = [[NSTextField alloc] initWithFrame:
        NSMakeRect(x, y, kColorPaneWidth - x - METRICS_CONTENT_SIDE_MARGIN,
                   METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [field setBezeled:NO];
    [field setDrawsBackground:NO];
    [field setEditable:NO];
    [field setSelectable:YES];
    [field setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [field setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [_mainView addSubview:field];
    return field;
}

/* Returns a retained push button of the standard height, at least as wide
   as the standard minimum. */
- (NSButton *)newButtonWithTitle:(NSString *)title action:(SEL)action
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setTitle:title];
    [button setButtonType:NSMomentaryPushInButton];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTarget:self];
    [button setAction:action];
    [button sizeToFit];
    NSRect frame = [button frame];
    frame.size.width = MAX(NSWidth(frame), METRICS_BUTTON_MIN_WIDTH);
    frame.size.height = METRICS_BUTTON_HEIGHT;
    [button setFrame:frame];
    [_mainView addSubview:button];
    return button;
}

- (NSView *)createMainView
{
    if (_mainView) {
        return _mainView;
    }

    _labelWidth = [self widthOfLabels:@[PPLocalizedString(@"Display:"),
                                        PPLocalizedString(@"Profile:"),
                                        PPLocalizedString(@"Device Class:"),
                                        PPLocalizedString(@"Copyright:"),
                                        PPLocalizedString(@"Calibration Curve:")]];

    const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    const CGFloat fieldX = METRICS_CONTENT_SIDE_MARGIN + _labelWidth + METRICS_SPACE_8;
    const CGFloat right = kColorPaneWidth - METRICS_CONTENT_SIDE_MARGIN;

    _mainView = [[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, kColorPaneWidth, kColorPaneHeight)];
    [_mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    CGFloat y = kColorPaneHeight - METRICS_SPACE_20 - rowH;
    [self addLabel:PPLocalizedString(@"Display:") atY:y];
    _displayPopup = [[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(fieldX, y, right - fieldX, rowH)];
    [_displayPopup setTarget:self];
    [_displayPopup setAction:@selector(displaySelectionChanged:)];
    [_displayPopup setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [_mainView addSubview:_displayPopup];

    y -= METRICS_SPACE_20 + rowH;
    [self addLabel:PPLocalizedString(@"Profile:") atY:y];
    _profileNameField = [self newValueFieldAtY:y];
    [_profileNameField setStringValue:PPLocalizedString(@"None")];

    y -= METRICS_SPACE_8 + rowH;
    _selectProfileButton = [self newButtonWithTitle:PPLocalizedString(@"Choose Profile...")
                                             action:@selector(selectProfile:)];
    [_selectProfileButton setFrameOrigin:NSMakePoint(fieldX, y)];
    [_selectProfileButton setAutoresizingMask:NSViewMinYMargin];

    y -= METRICS_SPACE_20 + rowH;
    [self addLabel:PPLocalizedString(@"Device Class:") atY:y];
    _deviceClassField = [self newValueFieldAtY:y];

    y -= rowH;
    [self addLabel:PPLocalizedString(@"Copyright:") atY:y];
    _copyrightField = [self newValueFieldAtY:y];

    y -= rowH;
    /* The video card gamma table is what actually changes the screen; a
       profile without one only describes the display. */
    [self addLabel:PPLocalizedString(@"Calibration Curve:") atY:y];
    _vcgtField = [self newValueFieldAtY:y];

    /* Calibrate is an alternate action, so it sits at the left; Apply is the
       action the tab is about and sits rightmost, Revert to its left. */
    const CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
    _calibrateButton = [self newButtonWithTitle:PPLocalizedString(@"Calibrate...")
                                         action:@selector(openCalibrator:)];
    [_calibrateButton setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, buttonY)];
    [_calibrateButton setAutoresizingMask:NSViewMaxYMargin];

    _applyButton = [self newButtonWithTitle:PPLocalizedString(@"Apply") action:@selector(applyProfile:)];
    [_applyButton setFrameOrigin:NSMakePoint(right - NSWidth([_applyButton frame]), buttonY)];
    [_applyButton setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin];
    [_applyButton setEnabled:NO];

    _revertButton = [self newButtonWithTitle:PPLocalizedString(@"Revert") action:@selector(revertProfile:)];
    [_revertButton setFrameOrigin:NSMakePoint(NSMinX([_applyButton frame])
                                              - METRICS_BUTTON_HORIZ_INTERSPACE
                                              - NSWidth([_revertButton frame]), buttonY)];
    [_revertButton setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin];
    [_revertButton setEnabled:NO];

    return _mainView;
}

- (void)tabDidShow
{
    [self refreshDisplayList];
}

- (void)tabDidHide
{
}

- (void)refreshDisplayList
{
    [_displayPopup removeAllItems];

    NSArray *displays = [_displayManager listDisplays];
    if ([displays count] == 0) {
        [_displayPopup addItemWithTitle:PPLocalizedString(@"No displays found")];
        [_displayPopup setEnabled:NO];
        [_selectProfileButton setEnabled:NO];
        return;
    }

    [_displayPopup setEnabled:YES];
    [_selectProfileButton setEnabled:YES];

    NSString *previousSelection = [[_selectedDisplayName retain] autorelease];
    [_selectedDisplayName release];
    _selectedDisplayName = nil;

    for (NSString *name in displays) {
        [_displayPopup addItemWithTitle:name];
    }

    if (previousSelection && [_displayPopup itemWithTitle:previousSelection]) {
        [_displayPopup selectItemWithTitle:previousSelection];
        _selectedDisplayName = [previousSelection retain];
    } else {
        [_displayPopup selectItemAtIndex:0];
        _selectedDisplayName = [[_displayPopup titleOfSelectedItem] retain];
    }

    [self displaySelectionChanged:nil];
}

- (void)displaySelectionChanged:(id)sender
{
    NSString *name = [_displayPopup titleOfSelectedItem];
    if (!name) return;
    [_selectedDisplayName release];
    _selectedDisplayName = [name retain];
    [_selectedProfilePath release];
    _selectedProfilePath = [[_profilePaths objectForKey:name] retain];
    if (!_selectedProfilePath) {
        _selectedProfilePath = [[_displayManager savedProfileForDisplay:name] retain];
        if (_selectedProfilePath) {
            [_profilePaths setObject:_selectedProfilePath forKey:name];
        }
    }
    [self updateProfileMetadata];
    [self updateButtonStates];
}

- (void)selectProfile:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseFiles:YES];
    [panel setCanChooseDirectories:NO];
    [panel setAllowsMultipleSelection:NO];
    [panel setAllowedFileTypes:@[@"icc", @"icm"]];
    [panel setTitle:PPLocalizedString(@"Choose Color Profile")];

    if ([panel runModal] == NSFileHandlingPanelOKButton) {
        NSURL *url = [[panel URLs] lastObject];
        if (url) {
            NSString *path = [url path];
            NSString *name = [_displayPopup titleOfSelectedItem];
            if (name && path) {
                [_profilePaths setObject:path forKey:name];
                [_selectedProfilePath release];
                _selectedProfilePath = [path retain];
                [self updateProfileMetadata];
                [self updateButtonStates];
            }
        }
    }
}

- (void)applyProfile:(id)sender
{
    NSString *name = [_displayPopup titleOfSelectedItem];
    NSString *path = [_profilePaths objectForKey:name];
    if (!name || !path) return;

    BOOL ok = [_profileApplier applyProfile:path forDisplay:name];
    if (ok) {
        [_displayManager saveProfile:path forDisplay:name];
        [self updateButtonStates];
    }
}

- (void)revertProfile:(id)sender
{
    NSString *name = [_displayPopup titleOfSelectedItem];
    if (!name) return;

    BOOL ok = [_profileApplier revertForDisplay:name];
    if (ok) {
        [_profilePaths removeObjectForKey:name];
        [_displayManager saveProfile:nil forDisplay:name];
        [_selectedProfilePath release];
        _selectedProfilePath = nil;
        [self updateProfileMetadata];
        [self updateButtonStates];
    }
}

- (void)updateProfileMetadata
{
    NSString *path = _selectedProfilePath;

    if (!path) {
        [_profileNameField setStringValue:PPLocalizedString(@"None")];
        [_deviceClassField setStringValue:@""];
        [_copyrightField setStringValue:@""];
        [_vcgtField setStringValue:@""];
        return;
    }

    NSDictionary *info = [_profileParser parseProfileAtPath:path];
    if (info) {
        [_profileNameField setStringValue:[info objectForKey:@"description"] ?: PPLocalizedString(@"Unknown")];
        [_deviceClassField setStringValue:[info objectForKey:@"deviceClass"] ?: @""];
        [_copyrightField setStringValue:[info objectForKey:@"copyright"] ?: @""];
        BOOL hasVCGT = [[info objectForKey:@"hasVCGT"] boolValue];
        [_vcgtField setStringValue:hasVCGT ? PPLocalizedString(@"Yes") : PPLocalizedString(@"No")];
    } else {
        [_profileNameField setStringValue:PPLocalizedString(@"Error reading profile")];
        [_deviceClassField setStringValue:@""];
        [_copyrightField setStringValue:@""];
        [_vcgtField setStringValue:@""];
    }
}

- (void)updateButtonStates
{
    NSString *name = [_displayPopup titleOfSelectedItem];
    NSString *path = [_profilePaths objectForKey:name];
    BOOL hasProfile = (path != nil);
    BOOL hasActive = ([_profileApplier activeProfileForDisplay:name] != nil);

    [_applyButton setEnabled:hasProfile];
    [_revertButton setEnabled:hasActive];
}

- (void)openCalibrator:(id)sender
{
    NSString *path = @"/System/Applications/Utilities/ColorAssistant.app";
    /* launchApplication: connects to the target app via DO and can block
       while it is starting.  Keep it off the main thread so the pref pane
       UI never freezes during the launch. */
    [NSThread detachNewThreadWithBlock: ^{
        [[NSWorkspace sharedWorkspace] launchApplication:path];
    }];
}

@end
