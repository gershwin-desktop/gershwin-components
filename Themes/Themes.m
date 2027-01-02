/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <GNUstepGUI/GSTheme.h>
#import "Themes.h"
#import "ThemeCatalog.h"
#import "PaneControls.h"
#import "PaneL10n.h"

static const NSInteger Columns = 3;
static const CGFloat CellWidth = 80.0;
static const CGFloat CellHeight = 72.0;
static const CGFloat IconSide = 48.0;
static const CGFloat ColumnHeight = 320.0;
static const CGFloat PreviewHeight = 180.0;

@implementation Themes

+ (BOOL)isCompatible
{
  return [[NSFileManager defaultManager]
    fileExistsAtPath: @"/System/Library/Themes"];
}

- (NSString *)mainNibName
{
  return nil;
}

- (NSView *)loadMainView
{
  if (_mainView == nil)
    {
      _mainView = [self createMainView];
      [self reloadThemes];
    }
  return _mainView;
}

- (void)willSelect
{
  [super willSelect];
  [self reloadThemes];
}

- (void)dealloc
{
  [themes release];
  [super dealloc];
}

- (NSImage *)imageNamed:(NSString *)resource
{
  NSString *path = [[self bundle] pathForResource: resource ofType: @"png"];

  return [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
}

- (NSTextField *)fieldInView:(NSView *)view frame:(NSRect)frame
{
  NSTextField *field = PaneLabel(@"", NSTextAlignmentLeft);

  [field setFrame: frame];
  [[field cell] setWraps: YES];
  [view addSubview: field];
  return field;
}

- (NSView *)createMainView
{
  const CGFloat gap = METRICS_SPACE_8;
  const CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
  const CGFloat bottom = buttonY + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
  const CGFloat top = bottom + ColumnHeight;
  /* The scroller and the bezel take their share of the width. */
  const CGFloat gridWidth = Columns * CellWidth + METRICS_SCROLLBAR_WIDTH + 4;
  const CGFloat rightX
    = METRICS_CONTENT_SIDE_MARGIN + gridWidth + METRICS_SPACE_16;
  const CGFloat rightW = PaneWidth - rightX - METRICS_CONTENT_SIDE_MARGIN;
  NSView *view;
  NSScrollView *scroll;
  NSButtonCell *prototype;
  CGFloat y;

  view = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, PaneWidth, top + METRICS_CONTENT_TOP_MARGIN)];

  prototype = [[[NSButtonCell alloc] init] autorelease];
  [prototype setButtonType: NSPushOnPushOffButton];
  [prototype setImagePosition: NSImageAbove];
  [prototype setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [prototype setLineBreakMode: NSLineBreakByTruncatingTail];

  grid = [[[NSMatrix alloc] initWithFrame: NSZeroRect
                                     mode: NSRadioModeMatrix
                                prototype: prototype
                             numberOfRows: 0
                          numberOfColumns: Columns] autorelease];
  [grid setCellSize: NSMakeSize(CellWidth, CellHeight)];
  [grid setIntercellSpacing: NSZeroSize];
  [grid setAllowsEmptySelection: YES];
  [grid setTarget: self];
  [grid setAction: @selector(themeClicked:)];

  scroll = [[[NSScrollView alloc] initWithFrame:
    NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, bottom, gridWidth, ColumnHeight)]
    autorelease];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  [scroll setDocumentView: grid];
  [view addSubview: scroll];

  y = top - PreviewHeight;
  previewView = [[[NSImageView alloc] initWithFrame:
    NSMakeRect(rightX, y, rightW, PreviewHeight)] autorelease];
  [previewView setImageScaling: NSImageScaleProportionallyDown];
  [view addSubview: previewView];

  y -= gap + PaneTextHeight;
  nameField = [self fieldInView: view
    frame: NSMakeRect(rightX, y, rightW, PaneTextHeight)];
  [nameField setFont: METRICS_FONT_SYSTEM_BOLD_13];
  y -= gap + 2 * PaneTextHeight;
  authorsField = [self fieldInView: view
    frame: NSMakeRect(rightX, y, rightW, 2 * PaneTextHeight)];
  y -= PaneTextHeight;
  versionField = [self fieldInView: view
    frame: NSMakeRect(rightX, y, rightW, PaneTextHeight)];
  y -= PaneTextHeight;
  licenseField = [self fieldInView: view
    frame: NSMakeRect(rightX, y, rightW, PaneTextHeight)];
  detailsField = [self fieldInView: view
    frame: NSMakeRect(rightX, bottom, rightW, y - gap - bottom)];

  saveButton = PanePushButton(PPLocalizedString(@"Save"), self,
                              @selector(save:));
  [saveButton setFrame: NSMakeRect(
    PaneWidth - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH,
    buttonY, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
  [view addSubview: saveButton];
  applyButton = PanePushButton(PPLocalizedString(@"Apply"), self,
                               @selector(apply:));
  [applyButton setFrame: NSMakeRect(
    NSMinX([saveButton frame]) - METRICS_BUTTON_HORIZ_INTERSPACE
    - METRICS_BUTTON_MIN_WIDTH, buttonY,
    METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
  [view addSubview: applyButton];

  return view;
}

- (ThemeInfo *)selectedTheme
{
  return [[grid selectedCell] representedObject];
}

- (void)reloadThemes
{
  NSString *current = [[[[NSUserDefaults standardUserDefaults]
    stringForKey: @"GSTheme"] lastPathComponent] stringByDeletingPathExtension];
  NSInteger rows, i;

  [themes release];
  themes = [[ThemeCatalog themesInLibraries:
    NSSearchPathForDirectoriesInDomains(NSAllLibrariesDirectory,
                                        NSAllDomainsMask, YES)] retain];
  rows = ([themes count] + Columns - 1) / Columns;
  [grid renewRows: rows columns: Columns];
  [grid deselectAllCells];
  for (i = 0; i < rows * Columns; i++)
    {
      NSButtonCell *cell = [grid cellAtRow: i / Columns column: i % Columns];
      ThemeInfo *theme = nil;
      NSImage *icon = nil;

      if (i < (NSInteger)[themes count])
        {
          theme = [themes objectAtIndex: i];
          icon = [theme iconPath]
            ? [[[NSImage alloc] initWithContentsOfFile: [theme iconPath]]
                autorelease]
            : [self imageNamed: @"ThemeIcon"];
          [icon setScalesWhenResized: YES];
          [icon setSize: NSMakeSize(IconSide, IconSide)];
        }
      [cell setTitle: theme ? [theme name] : @""];
      [cell setImage: icon];
      [cell setRepresentedObject: theme];
      [cell setEnabled: theme != nil];
      [cell setTransparent: theme == nil];
      if (theme != nil && [[theme name] isEqualToString: current])
        {
          [grid selectCellAtRow: i / Columns column: i % Columns];
        }
    }
  [grid sizeToCells];
  [grid setNeedsDisplay: YES];
  [self showSelection];
}

- (NSString *)line:(NSString *)label value:(NSString *)value
{
  if ([value length] == 0)
    {
      return @"";
    }
  return [NSString stringWithFormat: @"%@ %@", label, value];
}

- (void)showSelection
{
  ThemeInfo *theme = [self selectedTheme];
  NSImage *preview = nil;

  if (theme != nil)
    {
      if ([theme path] == nil)
        {
          preview = [self imageNamed: @"GNUstepPreview"];
        }
      else if ([theme previewPath] != nil)
        {
          preview = [[[NSImage alloc]
            initWithContentsOfFile: [theme previewPath]] autorelease];
        }
      else
        {
          preview = [self imageNamed: @"NoPreview"];
        }
    }
  [previewView setImage: preview];
  [nameField setStringValue: theme ? [theme name] : @""];
  [authorsField setStringValue: [self line: PPLocalizedString(@"Authors:")
    value: [[theme authors] componentsJoinedByString: @", "]]];
  [versionField setStringValue: [self line: PPLocalizedString(@"Version:")
                                     value: [theme version]]];
  [licenseField setStringValue: [self line: PPLocalizedString(@"License:")
                                     value: [theme license]]];
  [detailsField setStringValue: [theme details] ? [theme details] : @""];
  [applyButton setEnabled: theme != nil];
  [saveButton setEnabled: theme != nil];
}

- (void)themeClicked:(id)sender
{
  [self showSelection];
}

/* A trial in this application only; nothing is stored. */
- (void)apply:(id)sender
{
  ThemeInfo *theme = [self selectedTheme];
  GSTheme *loaded = [GSTheme loadThemeNamed:
    [theme path] ? [theme path] : ThemeBuiltInName];

  if (loaded == nil)
    {
      NSRunAlertPanel(PPLocalizedString(@"Themes"),
        PPLocalizedString(@"The theme \"%@\" could not be loaded."),
        PPLocalizedString(@"OK"), nil, nil, [theme name]);
      return;
    }
  [GSTheme setTheme: loaded];
}

/* The built-in name is written too: removing the key would bring back the
 * system-wide default theme. */
- (void)save:(id)sender
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary *domain;

  [defaults synchronize];
  domain = [ThemeCatalog
    globalDomain: [defaults persistentDomainForName: NSGlobalDomain]
    settingTheme: [[self selectedTheme] name]];
  [defaults setPersistentDomain: domain forName: NSGlobalDomain];
  [defaults synchronize];
  [[NSDistributedNotificationCenter defaultCenter]
    postNotificationName: @"GSThemePreferenceDidChangeNotification"
                  object: nil];
}

@end
