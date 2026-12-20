/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "WindowsPane.h"
#import "WindowsPreferences.h"
#import "AppearanceMetrics.h"

static const CGFloat kPaneWidth = 640.0;
static const CGFloat kPaneHeight = 440.0;

@implementation WindowsPane

+ (BOOL)isCompatible { return YES; }

- (void)dealloc
{
    [_snapCheckbox release];
    [super dealloc];
}

- (NSTextField *)labelWithString:(NSString *)string frame:(NSRect)frame
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setStringValue:string];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    return label;
}

- (NSView *)loadMainView
{
    if (_mainView != nil) {
        return _mainView;
    }
    CGFloat contentWidth = kPaneWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPaneWidth, kPaneHeight)];
    [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    CGFloat y = kPaneHeight - METRICS_CONTENT_TOP_MARGIN - METRICS_BUTTON_HEIGHT;
    _snapCheckbox = [[NSButton alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, contentWidth, METRICS_BUTTON_HEIGHT)];
    [_snapCheckbox setButtonType:NSSwitchButton];
    [_snapCheckbox setTitle:PPLocalizedString(@"Snap windows to screen edges")];
    [_snapCheckbox setTarget:self];
    [_snapCheckbox setAction:@selector(snapChanged:)];
    [_snapCheckbox setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [view addSubview:_snapCheckbox];

    CGFloat captionHeight = 2 * 14.0;
    y -= captionHeight + METRICS_SPACE_8;
    NSTextField *caption = [self labelWithString:
        PPLocalizedString(@"When on, dragging a window to the edge or corner of the screen resizes it to half or quarter of the screen, or fills the screen at the top edge.")
        frame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN + 18.0, y,
                         contentWidth - 18.0, captionHeight)];
    [[caption cell] setWraps:YES];
    [caption setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
    [view addSubview:caption];

    _mainView = view;
    return _mainView;
}

- (NSString *)mainNibName
{
    return nil;
}

- (void)refresh
{
    BOOL on = [WindowsPreferences snapEnabledInSettings:[WindowsPreferences storedSettings]];
    [_snapCheckbox setState:on ? NSOnState : NSOffState];
}

- (void)mainViewDidLoad
{
    [self refresh];
}

- (void)didSelect
{
    [super didSelect];
    [self refresh];
}

- (void)snapChanged:(id)sender
{
    BOOL enabled = ([sender state] == NSOnState);
    NSDictionary *settings = [WindowsPreferences storedSettings];
    [WindowsPreferences storeSettings:
        [WindowsPreferences settings:settings withSnapEnabled:enabled]];
    [WindowsPreferences announceSnapEnabled:enabled];
}

@end
