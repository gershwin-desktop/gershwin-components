/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SWCheckingWindowController.h"
#import "AppearanceMetrics.h"

// As wide as an alert: the text starts right of the icon, as in one
static const float kWinWidth = METRICS_ALERT_MIN_WIDTH;
static const float kWinHeight = 155.0;
static const float kBarHeight = 20.0;
static const float kLineHeight = 20.0;
static const double kCheckedProgressShare = 0.95;

@interface SWCheckingWindowController ()
{
  NSTextField *_headlineField;
  NSProgressIndicator *_progressBar;
  NSTextField *_statusField;
  NSButton *_stopButton;
  BOOL _stopping;
}
@end

@implementation SWCheckingWindowController

@synthesize delegate = _delegate;

- (instancetype)init
{
  NSRect frame = NSMakeRect(0, 0, kWinWidth, kWinHeight);
  NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
  self = [super initWithWindow:window];
  if (self) {
    [window setTitle:NSLocalizedString(@"Software Update", nil)];
    [window center];
    [window setReleasedWhenClosed:NO];
    [window setDelegate:self];
    [self buildContent];
  }
  return self;
}

- (void)buildContent
{
  NSView *content = [[self window] contentView];
  float contentRight = kWinWidth - METRICS_CONTENT_SIDE_MARGIN;

  // Every other screen in this app has the icon beside its headline (per the
  // handoff mockup); this one was missing it entirely, with text starting at
  // the plain content margin instead of METRICS_TEXT_LEFT.
  _headlineField = [[NSTextField alloc] initWithFrame:
    NSMakeRect(METRICS_TEXT_LEFT, kWinHeight - METRICS_CONTENT_TOP_MARGIN - kLineHeight,
               contentRight - METRICS_TEXT_LEFT, kLineHeight)];
  [_headlineField setStringValue:NSLocalizedString(@"Checking for updates…", nil)];
  [_headlineField setFont:METRICS_FONT_SYSTEM_BOLD_13];
  [_headlineField setBezeled:NO];
  [_headlineField setDrawsBackground:NO];
  [_headlineField setEditable:NO];
  [_headlineField setSelectable:NO];
  [content addSubview:_headlineField];

  float progressY = NSMinY([_headlineField frame]) - METRICS_SPACE_16 - kBarHeight;
  _progressBar = [[NSProgressIndicator alloc] initWithFrame:
    NSMakeRect(METRICS_TEXT_LEFT, progressY,
               contentRight - METRICS_TEXT_LEFT, kBarHeight)];
  [_progressBar setStyle:NSProgressIndicatorStyleBar];
  [_progressBar setIndeterminate:NO];
  [_progressBar setMinValue:0.0];
  [_progressBar setMaxValue:1.0];
  [_progressBar setDoubleValue:0.0];
  [_progressBar setControlSize:NSControlSizeRegular];
  [content addSubview:_progressBar];

  float statusY = progressY - METRICS_SPACE_8 - kLineHeight;
  _statusField = [[NSTextField alloc] initWithFrame:
    NSMakeRect(METRICS_TEXT_LEFT, statusY,
               contentRight - METRICS_TEXT_LEFT, kLineHeight)];
  [_statusField setStringValue:NSLocalizedString(@"Contacting gershwin-desktop…", nil)];
  [_statusField setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [_statusField setTextColor:[NSColor disabledControlTextColor]];
  [_statusField setBezeled:NO];
  [_statusField setDrawsBackground:NO];
  [_statusField setEditable:NO];
  [_statusField setSelectable:NO];
  [content addSubview:_statusField];

  // Centered against the headline-to-status text block's span, matching the
  // same fix (and rationale) applied to every other icon+text screen in this
  // app - see -buildHeaderIn:contentRight: in SWMainWindowController.m.
  float textBlockTop = NSMaxY([_headlineField frame]);
  float textBlockBottom = NSMinY([_statusField frame]);
  float iconY = (textBlockTop + textBlockBottom) / 2.0 - METRICS_ICON_SIDE / 2.0;
  NSImageView *icon = [[NSImageView alloc] initWithFrame:
    NSMakeRect(METRICS_ICON_LEFT, iconY, METRICS_ICON_SIDE, METRICS_ICON_SIDE)];
  [icon setImage:[NSImage imageNamed:@"SoftwareUpdate"]];
  [content addSubview:icon];

  _stopButton = [[NSButton alloc] initWithFrame:
    NSMakeRect(contentRight - METRICS_BUTTON_MIN_WIDTH, METRICS_CONTENT_BOTTOM_MARGIN,
               METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
  [_stopButton setTitle:NSLocalizedString(@"Stop", nil)];
  [_stopButton setTarget:self];
  [_stopButton setAction:@selector(stopClicked:)];
  [_stopButton setKeyEquivalent:@"\033"];
  [content addSubview:_stopButton];
}

- (void)setStatusRepositoryName:(NSString *)name index:(NSUInteger)index total:(NSUInteger)total
{
  // Repositories already in flight when Stop was clicked keep reporting
  // progress for the few seconds it takes them to finish - without this
  // guard, one of those callbacks overwrites "Stopping..." with a fresh
  // progress line, and the button looks like it did nothing.
  if (_stopping) return;
  // The checker reports each repository as it finishes, so index of total is
  // the share done. The bar stops short of full because the work after the
  // last fetch (picking the default selection, building the list) is still
  // to come.
  if (total > 0) {
    [_progressBar setDoubleValue:kCheckedProgressShare * (double)index / (double)total];
  }
  [_statusField setStringValue:[NSString stringWithFormat:
    NSLocalizedString(@"Checked %@ (%lu of %lu)", nil), name,
    (unsigned long)index, (unsigned long)total]];
}

// Closing the window while the check runs means stopping it: a check only
// fetches, so there is nothing to protect.
- (BOOL)windowShouldClose:(id)sender
{
  if ([_stopButton isEnabled]) {
    [self stopClicked:nil];
  }
  return NO;
}

- (void)stopClicked:(id)sender
{
  // Nothing here can cancel a git fetch already in flight, so give
  // immediate feedback instead of leaving the button looking unresponsive
  // for however long the last handful of already-started fetches take to
  // finish - clicking Stop was silently doing nothing but taking effect
  // late, exactly as if the app had hung.
  _stopping = YES;
  [_stopButton setEnabled:NO];
  [_statusField setStringValue:NSLocalizedString(@"Stopping…", nil)];
  [[self delegate] checkingWindowControllerDidClickStop:self];
}

@end
