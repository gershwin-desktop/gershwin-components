/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TorrentStatusBar.h"
#import "TorrentFormat.h"
#import "TorrentIcons.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

static NSString *const kStatsModeKey = @"statusbar-stats";
static const NSInteger kSpeeds[] = { 50, 100, 250, 500, 1000, 2500, 5000, 10000 };
static const double kRatios[] = { 0.25, 0.50, 0.75, 1, 1.5, 2, 3 };

@implementation TorrentStatusBar
{
  id<TorrentSession> _session;
  NSPopUpButton *_options;
  NSButton *_altSpeed;
  NSTextField *_down;
  NSTextField *_up;
  NSTextField *_stats;
  NSPopUpButton *_mode;
}

- (NSPopUpButton *)pullDown: (NSRect)frame image: (NSImage *)image
{
  NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame: frame pullsDown: YES];
  [button addItemWithTitle: @""];
  [[button itemAtIndex: 0] setImage: image];
  [[button cell] setArrowPosition: NSPopUpArrowAtBottom];
  return button;
}

- (instancetype)initWithFrame: (NSRect)frame session: (id<TorrentSession>)session
{
  self = [super initWithFrame: frame];
  if (self == nil)
    {
      return nil;
    }
  _session = session;
  [[NSUserDefaults standardUserDefaults] registerDefaults: @{kStatsModeKey: @"total-ratio"}];

  _options = [self pullDown: NSMakeRect(6, 3, 44, 24)
                      image: [TorrentIcons imageForGlyph: TorrentGlyphOptions size: 16]];
  [_options setToolTip: @"Options"];
  [self addSubview: _options];
  /* Not a menu delegate: changing the items would ask for an update again. */
  [[NSNotificationCenter defaultCenter] addObserver: self
                                           selector: @selector(buildOptionsMenu)
                                               name: NSPopUpButtonCellWillPopUpNotification
                                             object: [_options cell]];
  [self buildOptionsMenu];

  _altSpeed = [[NSButton alloc] initWithFrame: NSMakeRect(56, 3, 32, 24)];
  [_altSpeed setButtonType: NSPushOnPushOffButton];
  [_altSpeed setImagePosition: NSImageOnly];
  [_altSpeed setImage: [TorrentIcons imageForGlyph: TorrentGlyphTurtle size: 16]];
  [_altSpeed setTarget: self];
  [_altSpeed setAction: @selector(toggleAltSpeed:)];
  [self addSubview: _altSpeed];

  CGFloat width = NSWidth(frame);
  _down = TorrentLabel(@"", NSMakeRect(width - 480, 5, 110, 20));
  [_down setAlignment: NSTextAlignmentRight];
  _up = TorrentLabel(@"", NSMakeRect(width - 365, 5, 110, 20));
  [_up setAlignment: NSTextAlignmentRight];
  _stats = TorrentLabel(@"", NSMakeRect(width - 250, 5, 200, 20));
  [_stats setAlignment: NSTextAlignmentRight];
  _mode = [self pullDown: NSMakeRect(width - 46, 3, 40, 24)
                   image: [TorrentIcons imageForGlyph: TorrentGlyphNetwork size: 14]];
  for (NSView *view in @[_down, _up, _stats, _mode])
    {
      [view setAutoresizingMask: NSViewMinXMargin];
      [self addSubview: view];
    }
  [self buildStatsMenu];
  [self refreshTotals];
  return self;
}

#pragma mark - Menus

- (NSMenuItem *)item: (NSString *)title action: (SEL)action menu: (NSMenu *)menu value: (id)value
{
  NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle: title action: action keyEquivalent: @""];
  [item setTarget: self];
  [item setRepresentedObject: value];
  return item;
}

- (NSMenu *)speedMenu: (NSString *)title limitKey: (NSString *)key
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle: title];
  NSString *enabledKey = [key stringByAppendingString: @"-enabled"];
  NSInteger current = [_session integerSettingForKey: key];
  BOOL limited = [_session boolSettingForKey: enabledKey];

  [[self item: @"Unlimited" action: @selector(unlimit:) menu: menu value: enabledKey]
    setState: limited ? NSOffState : NSOnState];
  [[self item: [@"Limited at " stringByAppendingString: [TorrentFormat speedString: current]]
       action: @selector(setSpeedLimit:) menu: menu value: @[key, @(current)]]
    setState: limited ? NSOnState : NSOffState];
  [menu addItem: [NSMenuItem separatorItem]];
  for (NSUInteger index = 0; index < sizeof(kSpeeds) / sizeof(kSpeeds[0]); index++)
    {
      [self item: [TorrentFormat speedString: kSpeeds[index]]
          action: @selector(setSpeedLimit:) menu: menu value: @[key, @(kSpeeds[index])]];
    }
  return menu;
}

- (NSMenu *)ratioMenu
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Stop Seeding at Ratio"];
  double current = [_session doubleSettingForKey: @"ratio-limit"];
  BOOL limited = [_session boolSettingForKey: @"ratio-limit-enabled"];

  [[self item: @"Seed Forever" action: @selector(unlimit:) menu: menu value: @"ratio-limit-enabled"]
    setState: limited ? NSOffState : NSOnState];
  [[self item: [NSString stringWithFormat: @"Stop at Ratio (%@)", [TorrentFormat ratioString: current]]
       action: @selector(setRatio:) menu: menu value: @(current)]
    setState: limited ? NSOnState : NSOffState];
  [menu addItem: [NSMenuItem separatorItem]];
  for (NSUInteger index = 0; index < sizeof(kRatios) / sizeof(kRatios[0]); index++)
    {
      [self item: [TorrentFormat ratioString: kRatios[index]] action: @selector(setRatio:) menu: menu
           value: @(kRatios[index])];
    }
  return menu;
}

/* Rebuilt before every opening so that it shows the limits in force. */
- (void)buildOptionsMenu
{
  NSMenu *menu = [_options menu];

  while ([menu numberOfItems] > 1)
    {
      [menu removeItemAtIndex: 1];
    }
  NSArray *submenus = @[
    [self speedMenu: @"Limit Download Speed" limitKey: @"speed-limit-down"],
    [self speedMenu: @"Limit Upload Speed" limitKey: @"speed-limit-up"],
    [NSMenu new],
    [self ratioMenu],
  ];
  for (NSMenu *submenu in submenus)
    {
      if ([submenu numberOfItems] == 0)
        {
          [menu addItem: [NSMenuItem separatorItem]];
          continue;
        }
      NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle: [submenu title] action: NULL keyEquivalent: @""];
      [menu setSubmenu: submenu forItem: item];
    }
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

- (void)buildStatsMenu
{
  NSMenu *menu = [_mode menu];
  NSArray *modes = @[
    @[@"Total Ratio", @"total-ratio"], @[@"Total Transfer", @"total-transfer"],
    @[@"Session Ratio", @"session-ratio"], @[@"Session Transfer", @"session-transfer"],
  ];
  for (NSArray *mode in modes)
    {
      [self item: mode[0] action: @selector(chooseStatsMode:) menu: menu value: mode[1]];
    }
}

#pragma mark - Actions

- (void)unlimit: (NSMenuItem *)sender
{
  [_session setBoolSetting: NO forKey: [sender representedObject]];
  [self refreshTotals];
}

- (void)setSpeedLimit: (NSMenuItem *)sender
{
  NSString *key = [sender representedObject][0];
  [_session setIntegerSetting: [[sender representedObject][1] integerValue] forKey: key];
  [_session setBoolSetting: YES forKey: [key stringByAppendingString: @"-enabled"]];
  [self buildOptionsMenu];
}

- (void)setRatio: (NSMenuItem *)sender
{
  [_session setDoubleSetting: [[sender representedObject] doubleValue] forKey: @"ratio-limit"];
  [_session setBoolSetting: YES forKey: @"ratio-limit-enabled"];
  [self buildOptionsMenu];
}

- (void)chooseStatsMode: (NSMenuItem *)sender
{
  [[NSUserDefaults standardUserDefaults] setObject: [sender representedObject] forKey: kStatsModeKey];
  [self refreshTotals];
}

- (void)toggleAltSpeed: (id)sender
{
  BOOL enabled = [_altSpeed state] == NSOnState;

  [_session setBoolSetting: enabled forKey: @"alt-speed-enabled"];
  [self refreshTotals];
}

#pragma mark - Showing

- (void)showDownload: (double)down upload: (double)up sending: (BOOL)sending receiving: (BOOL)receiving
{
  [_down setStringValue: [TorrentFormat downloadSpeedString: down]];
  [_down setHidden: !sending];
  [_up setStringValue: [TorrentFormat uploadSpeedString: up]];
  [_up setHidden: !(sending || receiving)];
}

- (void)refreshTotals
{
  BOOL alt = [_session boolSettingForKey: @"alt-speed-enabled"];
  [_altSpeed setState: alt ? NSOnState : NSOffState];
  NSString *limits = [NSString stringWithFormat: @"%@ down, %@ up",
                       [TorrentFormat speedString: [_session integerSettingForKey: @"alt-speed-down"]],
                       [TorrentFormat speedString: [_session integerSettingForKey: @"alt-speed-up"]]];
  [_altSpeed setToolTip: [NSString stringWithFormat: alt ? @"Click to disable Temporary Speed Limits\n (%@)"
                                                      : @"Click to enable Temporary Speed Limits\n (%@)", limits]];

  NSString *mode = [[NSUserDefaults standardUserDefaults] stringForKey: kStatsModeKey];
  BOOL session = [mode hasPrefix: @"session"];
  TorrentStats *stats = session ? [_session sessionStats] : [_session cumulativeStats];

  if ([mode hasSuffix: @"transfer"])
    {
      [_stats setStringValue: [NSString stringWithFormat: @"Down: %@, Up: %@",
                                [TorrentFormat storageString: stats.downloaded],
                                [TorrentFormat storageString: stats.uploaded]]];
    }
  else
    {
      [_stats setStringValue: [NSString stringWithFormat: @"Ratio: %@", [TorrentFormat ratioString: stats.ratio]]];
    }
  for (NSMenuItem *item in [[_mode menu] itemArray])
    {
      [item setState: [[item representedObject] isEqualToString: mode] ? NSOnState : NSOffState];
    }
}

@end
