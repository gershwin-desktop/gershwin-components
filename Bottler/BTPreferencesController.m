/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPreferencesController.h"
#import "AppearanceMetrics.h"
#import "BTSettings.h"

static const CGFloat textWidth = 380;
/* From the left edge of a checkbox to its title. */
static const CGFloat titleInset = 20;

@implementation BTPreferencesController

@synthesize delegate = _delegate;

- (void)dealloc
{
    [_window setDelegate:nil];
    [_window release];
    [super dealloc];
}

/* Below what is there; returns the lower edge. */
- (CGFloat)addButton:(NSButton **)button title:(NSString *)title explanation:(NSString *)explanation
              toView:(NSView *)view below:(CGFloat)top
{
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    NSButton *box = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [box setButtonType:NSSwitchButton];
    [box setTitle:title];
    [box setTarget:self];
    [box setAction:@selector(change:)];
    [box sizeToFit];
    [box setFrameOrigin:NSMakePoint(left, top - NSHeight([box frame]))];
    [view addSubview:box];
    *button = box;

    NSTextField *text = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, textWidth, 0)] autorelease];
    [text setEditable:NO];
    [text setSelectable:NO];
    [text setBezeled:NO];
    [text setDrawsBackground:NO];
    [text setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [[text cell] setWraps:YES];
    [[text cell] setLineBreakMode:NSLineBreakByWordWrapping];
    [text setStringValue:explanation];
    CGFloat height = ceil([explanation boundingRectWithSize:NSMakeSize(textWidth, 1e6)
                                                 options:NSStringDrawingUsesLineFragmentOrigin
                                              attributes:@{ NSFontAttributeName: [text font] }].size.height);
    CGFloat bottom = NSMinY([box frame]) - METRICS_SPACE_8 - height;
    [text setFrame:NSMakeRect(left + titleInset, bottom, textWidth, height)];
    [view addSubview:text];
    return bottom;
}

- (NSWindow *)window
{
    if (_window != nil) {
        return _window;
    }
    /* Laid out downward from zero first, since the texts decide the height. */
    NSView *view = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    CGFloat bottom = [self addButton:&_layersButton
                               title:NSLocalizedString(@"Install programs in layers", @"Preference")
                         explanation:NSLocalizedString(
        @"All programs share one Windows, and each keeps only what it adds to it. This saves space, and the "
        @"installed files never change. Applies to programs you install from now on.", @"Below the preference")
                              toView:view below:0];
    bottom = [self addButton:&_allUsersButton
                       title:NSLocalizedString(@"Share the lower layers with all users of this computer", @"Preference")
                 explanation:NSLocalizedString(
        @"An administrator's password is needed when they are installed. Otherwise they are kept in your home folder. "
        @"Layers in your home folder are used first.", @"Below the preference")
                      toView:view below:bottom - METRICS_SPACE_20];
    CGFloat up = METRICS_CONTENT_BOTTOM_MARGIN - bottom;
    CGFloat right = 0;
    for (NSView *part in [view subviews]) {
        NSRect frame = [part frame];
        [part setFrameOrigin:NSMakePoint(NSMinX(frame), NSMinY(frame) + up)];
        right = MAX(right, NSMaxX(frame));
    }
    NSSize size = NSMakeSize(right + METRICS_CONTENT_SIDE_MARGIN, up + METRICS_CONTENT_TOP_MARGIN);
    [view setFrameSize:size];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                                          styleMask:NSTitledWindowMask | NSClosableWindowMask
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [_window setTitle:NSLocalizedString(@"Bottler Preferences", @"Title of the window")];
    [_window setReleasedWhenClosed:NO];
    [_window setContentView:view];
    [_window setDelegate:self];
    [_window center];
    [self showSettings];
    return _window;
}

- (void)showSettings
{
    [_layersButton setState:[BTSettings usesLayers] ? NSOnState : NSOffState];
    [_layersButton setEnabled:[BTSettings canTurnLayersOff]];
    [_allUsersButton setState:[BTSettings installsForAllUsers] ? NSOnState : NSOffState];
    [_allUsersButton setEnabled:[BTSettings usesLayers]];
}

- (void)change:(id)sender
{
    BOOL isOn = [sender state] == NSOnState;
    if (sender == _layersButton) {
        [BTSettings setUsesLayers:isOn];
    } else {
        [BTSettings setInstallsForAllUsers:isOn];
    }
    [self showSettings];
}

- (void)showWindow
{
    [[self window] makeKeyAndOrderFront:nil];
}

- (void)windowWillClose:(NSNotification *)notification
{
    (void)notification;
    [_delegate preferencesControllerDidClose:self];
}

@end
