/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "InternetModule.h"
#import "PaneControls.h"
#import "PaneL10n.h"

static const CGFloat LabelWidth = 180.0;
static const CGFloat PopUpWidth = 260.0;

@implementation InternetModule

- (NSString *)mainNibName
{
  return nil;
}

- (NSView *)loadMainView
{
  if (_mainView == nil)
    {
      _mainView = [self createMainView];
      [self reloadControls];
    }
  return _mainView;
}

- (void)willSelect
{
  [super willSelect];
  /* Browsers may have been installed since the pane was last shown. */
  [self reloadControls];
}

- (NSView *)createMainView
{
  const CGFloat rowH = METRICS_ICON_SIDE;
  const CGFloat popH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
  const CGFloat popY = METRICS_CONTENT_BOTTOM_MARGIN + (rowH - popH) / 2;
  const CGFloat gap = METRICS_SPACE_8;
  const CGFloat rowW = LabelWidth + gap + PopUpWidth + METRICS_SPACE_16 + rowH;
  const CGFloat x = (PaneWidth - rowW) / 2;
  NSView *view;
  NSTextField *label;

  view = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, PaneWidth, METRICS_CONTENT_TOP_MARGIN + rowH
               + METRICS_CONTENT_BOTTOM_MARGIN)];

  label = PaneLabel(PPLocalizedString(@"Default Web Browser:"),
                    NSTextAlignmentRight);
  [label setFrame: NSMakeRect(x, popY + (popH - PaneTextHeight) / 2,
                              LabelWidth, PaneTextHeight)];
  [view addSubview: label];

  browserPopUp = PanePopUp([NSArray array], self, @selector(browserChanged:));
  [browserPopUp setFrame: NSMakeRect(x + LabelWidth + gap, popY,
                                     PopUpWidth, popH)];
  [view addSubview: browserPopUp];

  iconView = [[[NSImageView alloc] initWithFrame:
    NSMakeRect(x + rowW - rowH, METRICS_CONTENT_BOTTOM_MARGIN,
               rowH, rowH)] autorelease];
  [iconView setImageScaling: NSImageScaleProportionallyDown];
  [view addSubview: iconView];

  return view;
}

- (void)showIconOfSelection
{
  NSString *app = [[browserPopUp selectedItem] representedObject];

  [iconView setImage:
    app ? [[NSWorkspace sharedWorkspace] appIconForApp: app] : nil];
}

- (void)reloadControls
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  NSString *best = [workspace getBestAppInRole: nil forScheme: @"http"];
  NSArray *apps = [[[workspace infoForScheme: @"http"] allKeys]
    sortedArrayUsingSelector: @selector(caseInsensitiveCompare:)];
  NSUInteger i;

  [browserPopUp removeAllItems];
  for (i = 0; i < [apps count]; i++)
    {
      NSString *app = [apps objectAtIndex: i];

      [browserPopUp addItemWithTitle: [app stringByDeletingPathExtension]];
      [[browserPopUp lastItem] setRepresentedObject: app];
    }
  /* -1 leaves nothing selected: no browser is the default yet. */
  [browserPopUp selectItemAtIndex:
    best ? [browserPopUp indexOfItemWithRepresentedObject: best] : -1];
  [browserPopUp setEnabled: [apps count] > 0];
  [self showIconOfSelection];
}

- (void)browserChanged:(id)sender
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  NSString *app = [[browserPopUp selectedItem] representedObject];

  [workspace setBestApp: app inRole: nil forScheme: @"http"];
  if ([[workspace infoForScheme: @"https"] objectForKey: app] != nil)
    {
      [workspace setBestApp: app inRole: nil forScheme: @"https"];
    }
  [self showIconOfSelection];
}

@end
