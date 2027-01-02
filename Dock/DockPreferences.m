/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */
#import "DockPreferences.h"
#import "DockSettings.h"
#import "PaneControls.h"
#import "PaneL10n.h"
#import "WorkspaceDomain.h"

static const CGFloat LabelWidth = 110.0;
/* Height the group box title takes from the content, on top of the padding. */
static const CGFloat TitleInset = 14.0;

@implementation DockPreferences

/* No nib: the pane is built in code so that the spacing follows
 * AppearanceMetrics.h. */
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
  [self reloadControls];
}

- (NSView *)createMainView
{
  const CGFloat pad = METRICS_SPACE_16;
  const CGFloat gap = METRICS_SPACE_8;
  const CGFloat checkH = METRICS_RADIO_BUTTON_SIZE;
  const CGFloat popH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
  const CGFloat textY = (popH - PaneTextHeight) / 2;
  const CGFloat boxH = TitleInset + 2 * pad + 2 * popH + 2 * checkH + 3 * gap;
  const CGFloat boxW = PaneWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
  const CGFloat fieldX = pad + LabelWidth + gap;
  NSView *view;
  NSView *content;
  NSBox *box;
  NSTextField *label;
  CGFloat cw, y;

  view = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, PaneWidth, METRICS_CONTENT_TOP_MARGIN + boxH
               + METRICS_CONTENT_BOTTOM_MARGIN)];
  box = [[[NSBox alloc] initWithFrame:
    NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN,
               boxW, boxH)] autorelease];
  [box setBoxType: NSBoxPrimary];
  [box setBorderType: NSBezelBorder];
  [box setTitlePosition: NSAtTop];
  [box setTitle: PPLocalizedString(@"Dock")];
  [view addSubview: box];
  content = [box contentView];
  cw = [content bounds].size.width;

  /* Rows are placed from the top of the box downwards. */
  y = [content bounds].size.height - pad - checkH;
  showCheck = PaneCheckbox(PPLocalizedString(@"Show Dock"), self,
                           @selector(showChanged:));
  [showCheck setFrame: NSMakeRect(pad, y, cw - 2 * pad, checkH)];
  [content addSubview: showCheck];

  y -= gap + popH;
  label = PaneLabel(PPLocalizedString(@"Position:"), NSTextAlignmentRight);
  [label setFrame: NSMakeRect(pad, y + textY, LabelWidth, PaneTextHeight)];
  [content addSubview: label];
  positionPopUp = PanePopUp([NSArray arrayWithObjects:
    PPLocalizedString(@"Left"), PPLocalizedString(@"Bottom"),
    PPLocalizedString(@"Right"), nil], self, @selector(positionChanged:));
  [positionPopUp setFrame: NSMakeRect(fieldX, y, cw - fieldX - pad, popH)];
  [content addSubview: positionPopUp];

  y -= gap + popH;
  label = PaneLabel(PPLocalizedString(@"Style:"), NSTextAlignmentRight);
  [label setFrame: NSMakeRect(pad, y + textY, LabelWidth, PaneTextHeight)];
  [content addSubview: label];
  stylePopUp = PanePopUp([NSArray arrayWithObjects:
    PPLocalizedString(@"Classic"), PPLocalizedString(@"Modern"), nil],
    self, @selector(styleChanged:));
  [stylePopUp setFrame: NSMakeRect(fieldX, y, cw - fieldX - pad, popH)];
  [content addSubview: stylePopUp];

  y -= gap + checkH;
  magnificationCheck = PaneCheckbox(PPLocalizedString(@"Magnification"), self,
                                    @selector(magnificationChanged:));
  [magnificationCheck setFrame: NSMakeRect(fieldX, y, cw - fieldX - pad, checkH)];
  [content addSubview: magnificationCheck];

  return view;
}

#pragma mark - defaults

- (DockSettings *)currentSettings
{
  return [[[DockSettings alloc] initWithDomain: WorkspaceDomainRead()] autorelease];
}

- (void)saveSettings:(DockSettings *)settings
{
  WorkspaceDomainMerge([settings changedDomain]);
}

- (void)reloadControls
{
  DockSettings *settings = [self currentSettings];
  BOOL visible = [settings dockVisible];

  [showCheck setState: visible ? NSOnState : NSOffState];
  [positionPopUp selectItemAtIndex:
    [DockSettings popupIndexForPosition: [settings position]]];
  [stylePopUp selectItemAtIndex: [settings style]];
  [magnificationCheck setState: [settings magnificationEnabled] ? NSOnState : NSOffState];

  [positionPopUp setEnabled: visible];
  [stylePopUp setEnabled: visible];
  [magnificationCheck setEnabled: visible];
}

#pragma mark - actions

- (void)showChanged:(id)sender
{
  DockSettings *settings = [self currentSettings];

  [settings setDockVisible: ([showCheck state] == NSOnState)];
  [self saveSettings: settings];
  [self reloadControls];
}

- (void)positionChanged:(id)sender
{
  DockSettings *settings = [self currentSettings];

  [settings setPosition:
    [DockSettings positionForPopupIndex: [positionPopUp indexOfSelectedItem]]];
  [self saveSettings: settings];
}

- (void)styleChanged:(id)sender
{
  DockSettings *settings = [self currentSettings];

  [settings setStyle: [stylePopUp indexOfSelectedItem] == 1
    ? DockSettingsStyleModern : DockSettingsStyleClassic];
  [self saveSettings: settings];
}

- (void)magnificationChanged:(id)sender
{
  DockSettings *settings = [self currentSettings];

  [settings setMagnificationEnabled: ([magnificationCheck state] == NSOnState)];
  [self saveSettings: settings];
}

@end
