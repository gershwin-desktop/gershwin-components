/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */
#import "DesktopBackgroundPreferences.h"
#import "DesktopBackgroundSettings.h"
#import "PaneControls.h"
#import "PaneL10n.h"
#import "WorkspaceDomain.h"

static const CGFloat LabelWidth = 110.0;
/* Height the group box title takes from the content, on top of the padding. */
static const CGFloat TitleInset = 14.0;

@implementation DesktopBackgroundPreferences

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
  const CGFloat boxH = TitleInset + 2 * pad + 3 * popH + checkH + 3 * gap;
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
  [box setTitle: PPLocalizedString(@"Desktop Background")];
  [view addSubview: box];
  content = [box contentView];
  cw = [content bounds].size.width;

  /* Rows are placed from the top of the box downwards. */
  y = [content bounds].size.height - pad - popH;
  label = PaneLabel(PPLocalizedString(@"Color:"), NSTextAlignmentRight);
  [label setFrame: NSMakeRect(pad, y + textY, LabelWidth, PaneTextHeight)];
  [content addSubview: label];
  colorWell = [[[NSColorWell alloc] initWithFrame:
    NSMakeRect(fieldX, y, 60, popH)] autorelease];
  [colorWell setTarget: self];
  [colorWell setAction: @selector(colorChanged:)];
  [content addSubview: colorWell];

  y -= gap + checkH;
  useImageCheck = PaneCheckbox(PPLocalizedString(@"Use Image"), self,
                               @selector(useImageChanged:));
  [useImageCheck setFrame: NSMakeRect(fieldX, y, cw - fieldX - pad, checkH)];
  [content addSubview: useImageCheck];

  y -= gap + popH;
  label = PaneLabel(PPLocalizedString(@"Image:"), NSTextAlignmentRight);
  [label setFrame: NSMakeRect(pad, y + textY, LabelWidth, PaneTextHeight)];
  [content addSubview: label];
  {
    NSButton *choose = PanePushButton(PPLocalizedString(@"Choose..."), self,
                                      @selector(chooseImage:));

    [choose setFrame: NSMakeRect(cw - pad - METRICS_BUTTON_MIN_WIDTH, y,
                                 METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [content addSubview: choose];
  }
  imageField = PaneLabel(@"", NSTextAlignmentLeft);
  [[imageField cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [imageField setFrame: NSMakeRect(fieldX, y + textY,
    cw - pad - METRICS_BUTTON_MIN_WIDTH - gap - fieldX, PaneTextHeight)];
  [content addSubview: imageField];

  y -= gap + popH;
  label = PaneLabel(PPLocalizedString(@"Style:"), NSTextAlignmentRight);
  [label setFrame: NSMakeRect(pad, y + textY, LabelWidth, PaneTextHeight)];
  [content addSubview: label];
  stylePopUp = PanePopUp([NSArray arrayWithObjects:
    PPLocalizedString(@"Center"), PPLocalizedString(@"Fit"),
    PPLocalizedString(@"Tile"), PPLocalizedString(@"Scale"), nil],
    self, @selector(styleChanged:));
  [stylePopUp setFrame: NSMakeRect(fieldX, y, cw - fieldX - pad, popH)];
  [content addSubview: stylePopUp];

  return view;
}

#pragma mark - defaults

- (DesktopBackgroundSettings *)currentSettings
{
  return [[[DesktopBackgroundSettings alloc]
    initWithDomain: WorkspaceDomainRead()] autorelease];
}

/* Workspace keeps its icon settings in the same "desktopinfo" dictionary,
 * so the whole merged dictionary is written back. */
- (void)saveSettings:(DesktopBackgroundSettings *)settings
{
  WorkspaceDomainMerge([NSDictionary dictionaryWithObject: [settings desktopInfo]
                                                   forKey: @"desktopinfo"]);
}

- (void)reloadControls
{
  DesktopBackgroundSettings *settings = [self currentSettings];
  NSString *path = [settings imagePath];
  BOOL useImage = [settings useImage];
  CGFloat r, g, b, a;

  [settings getRed: &r green: &g blue: &b alpha: &a];
  [colorWell setColor: [NSColor colorWithCalibratedRed: r green: g blue: b alpha: a]];
  [useImageCheck setState: useImage ? NSOnState : NSOffState];
  [imageField setStringValue: path ? path : PPLocalizedString(@"None")];
  [stylePopUp selectItemAtIndex: [settings style]];

  /* Without an image there is nothing to switch on or to style. */
  [useImageCheck setEnabled: path != nil];
  [stylePopUp setEnabled: useImage];
}

#pragma mark - actions

- (void)colorChanged:(id)sender
{
  DesktopBackgroundSettings *settings = [self currentSettings];
  NSColor *color = [[colorWell color]
    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  CGFloat r, g, b, a;

  [color getRed: &r green: &g blue: &b alpha: &a];
  [settings setRed: r green: g blue: b alpha: a];
  [self saveSettings: settings];
}

- (void)useImageChanged:(id)sender
{
  DesktopBackgroundSettings *settings = [self currentSettings];

  [settings setUseImage: ([useImageCheck state] == NSOnState)];
  [self saveSettings: settings];
  [self reloadControls];
}

- (void)chooseImage:(id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  DesktopBackgroundSettings *settings;
  NSString *path;

  [panel setAllowsMultipleSelection: NO];
  [panel setCanChooseDirectories: NO];
  [panel setAllowedFileTypes: [NSImage imageFileTypes]];
  if ([panel runModal] != NSOKButton)
    {
      return;
    }

  path = [[panel URL] path];
  settings = [self currentSettings];
  [settings setImagePath: path];
  /* Picking an image is asking to see it. */
  [settings setUseImage: YES];
  [self saveSettings: settings];
  [self reloadControls];
}

- (void)styleChanged:(id)sender
{
  DesktopBackgroundSettings *settings = [self currentSettings];

  [settings setStyle: (DesktopBackgroundStyle)[stylePopUp indexOfSelectedItem]];
  [self saveSettings: settings];
}

@end
