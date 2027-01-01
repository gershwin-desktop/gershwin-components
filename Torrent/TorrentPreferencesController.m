/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TorrentPreferencesController.h"
#import "TorrentFormat.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

/* Row types, named after the controls Transmission-Qt's dialog uses. */
static NSString *const kRowCheck = @"check";
static NSString *const kRowCheckSpin = @"checkSpin";
static NSString *const kRowCheckText = @"checkText";
static NSString *const kRowCheckPath = @"checkPath";
static NSString *const kRowSpin = @"spin";
static NSString *const kRowDouble = @"double";
static NSString *const kRowText = @"text";
static NSString *const kRowPath = @"path";
static NSString *const kRowPopup = @"popup";
static NSString *const kRowSchedule = @"schedule";
static NSString *const kRowTrackers = @"trackers";
static NSString *const kRowInfo = @"info";
static NSString *const kRowAction = @"action";

static const CGFloat kRowHeight = 24;
static const CGFloat kRowSpacing = 6;
static const CGFloat kLabelWidth = 260;
static const CGFloat kGroupPadding = 12;
static const CGFloat kTabMargin = 14;
static const CGFloat kWindowWidth = 560;

/* Pages lay their groups out from the top; a view with the default origin at
 * the bottom would leave the free space above the groups when the tab is taller
 * than the page. */
@interface TorrentFlippedView : NSView
@end

@implementation TorrentFlippedView
- (BOOL)isFlipped
{
  return YES;
}
@end
static const CGFloat kWindowHeight = 640;
static const CGFloat kCheckFieldRowHeight = 50;
static const CGFloat kTrackersHeight = 110;

/* Binding of one control to one libtransmission setting. */
@interface TorrentPreferenceBinding : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, strong) id control;
@property (nonatomic, strong) NSControl *companion;
@property (nonatomic, copy) NSString *enabledByKey;
@end

@implementation TorrentPreferenceBinding
@end

static NSTextField *NumberField(NSRect frame)
{
  NSTextField *field = [[NSTextField alloc] initWithFrame: frame];
  NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
  [formatter setNumberStyle: NSNumberFormatterDecimalStyle];
  [formatter setAllowsFloats: YES];
  [field setFormatter: formatter];
  return field;
}

/* Sunday first, as the English locale of Transmission-Qt lists them. */
static NSArray<NSArray *> *DayOptions(void)
{
  return @[
    @[@"Sunday", @(1 << 0)],
    @[@"Monday", @(1 << 1)],
    @[@"Tuesday", @(1 << 2)],
    @[@"Wednesday", @(1 << 3)],
    @[@"Thursday", @(1 << 4)],
    @[@"Friday", @(1 << 5)],
    @[@"Saturday", @(1 << 6)],
  ];
}

@implementation TorrentPreferencesController
{
  id<TorrentSession> _engine;
  NSMutableArray<TorrentPreferenceBinding *> *_bindings;
  NSTabView *_tabView;
  NSMutableDictionary<NSString *, NSTextField *> *_statusLines;
}

- (instancetype)initWithSession: (id<TorrentSession>)engine
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(120, 120, kWindowWidth, kWindowHeight)
              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                backing: NSBackingStoreBuffered
                  defer: NO];
  self = [super initWithWindow: window];
  if (self == nil)
    {
      return nil;
    }
  _engine = engine;
  _bindings = [NSMutableArray array];
  _statusLines = [NSMutableDictionary dictionary];
  [window setTitle: @"Preferences"];
  [self buildTabs];
  [self loadValues];
  return self;
}

#pragma mark - Layout

/* Each tab is a list of groups; each group a list of rows. A row is a
 * dictionary so the whole dialog reads as one table of the Qt layout. */
- (NSArray<NSDictionary *> *)tabSpecs
{
  return @[
    @{@"title": @"Speed", @"groups": @[
      @{@"title": @"Speed Limits", @"rows": @[
        @{@"type": kRowCheckSpin, @"label": @"Upload:", @"key": @"speed-limit-up-enabled", @"spinKey": @"speed-limit-up", @"suffix": @"kB/s"},
        @{@"type": kRowCheckSpin, @"label": @"Download:", @"key": @"speed-limit-down-enabled", @"spinKey": @"speed-limit-down", @"suffix": @"kB/s"},
      ]},
      @{@"title": @"Alternative Speed Limits", @"rows": @[
        @{@"type": kRowInfo, @"label": @"Override normal speed limits manually or at scheduled times"},
        @{@"type": kRowSpin, @"label": @"Upload:", @"key": @"alt-speed-up", @"suffix": @"kB/s"},
        @{@"type": kRowSpin, @"label": @"Download:", @"key": @"alt-speed-down", @"suffix": @"kB/s"},
        @{@"type": kRowSchedule, @"label": @"Scheduled times:", @"key": @"alt-speed-time-enabled", @"beginKey": @"alt-speed-time-begin", @"endKey": @"alt-speed-time-end"},
        @{@"type": kRowPopup, @"label": @"On days:", @"key": @"alt-speed-time-day", @"enabledBy": @"alt-speed-time-enabled", @"items": @"days"},
      ]},
    ]},
    @{@"title": @"Downloading", @"groups": @[
      @{@"title": @"Adding", @"rows": @[
        @{@"type": kRowCheckPath, @"label": @"Automatically add .torrent files from:", @"key": @"watch-dir-enabled", @"pathKey": @"watch-dir"},
        @{@"type": kRowCheck, @"label": @"Show the Torrent Options dialog", @"key": @"show-options-window"},
        @{@"type": kRowCheck, @"label": @"Start added torrents", @"key": @"start-added-torrents"},
        @{@"type": kRowCheck, @"label": @"Detect new torrents from clipboard", @"key": @"read-clipboard"},
        @{@"type": kRowCheck, @"label": @"Move the .torrent file to the trash", @"key": @"trash-original-torrent-files"},
        @{@"type": kRowPath, @"label": @"Save to Location:", @"key": @"download-dir"},
        @{@"type": kRowAction, @"action": @"freeSpace"},
      ]},
      @{@"title": @"Download Queue", @"rows": @[
        @{@"type": kRowSpin, @"label": @"Maximum active downloads:", @"key": @"download-queue-size"},
        @{@"type": kRowSpin, @"label": @"Download is inactive if data sharing stopped:", @"key": @"queue-stalled-minutes", @"suffix": @"minutes"},
      ]},
      @{@"title": @"Incomplete", @"rows": @[
        @{@"type": kRowCheck, @"label": @"Append \".part\" to incomplete files' names", @"key": @"rename-partial-files"},
        @{@"type": kRowCheckPath, @"label": @"Keep incomplete files in:", @"key": @"incomplete-dir-enabled", @"pathKey": @"incomplete-dir"},
        @{@"type": kRowCheckText, @"label": @"Call script when downloading is completed:", @"key": @"script-torrent-done-enabled", @"textKey": @"script-torrent-done-filename"},
      ]},
    ]},
    @{@"title": @"Seeding", @"groups": @[
      @{@"title": @"Limits", @"rows": @[
        @{@"type": kRowCheckSpin, @"label": @"Stop seeding at ratio:", @"key": @"ratio-limit-enabled", @"spinKey": @"ratio-limit", @"double": @YES},
        @{@"type": kRowCheckSpin, @"label": @"Stop seeding if idle for:", @"key": @"idle-seeding-limit-enabled", @"spinKey": @"idle-seeding-limit", @"suffix": @"minutes"},
        @{@"type": kRowCheckText, @"label": @"Call script when seeding is completed:", @"key": @"script-torrent-done-seeding-enabled", @"textKey": @"script-torrent-done-seeding-filename"},
      ]},
    ]},
    @{@"title": @"Privacy", @"groups": @[
      @{@"title": @"Encryption", @"rows": @[
        @{@"type": kRowPopup, @"label": @"Encryption mode:", @"key": @"encryption", @"items": @"encryption"},
      ]},
      @{@"title": @"Blocklist", @"rows": @[
        @{@"type": kRowCheckText, @"label": @"Enable blocklist:", @"key": @"blocklist-enabled", @"textKey": @"blocklist-url"},
        @{@"type": kRowAction, @"action": @"blocklist", @"button": @"Update", @"enabledBy": @"blocklist-enabled"},
        @{@"type": kRowCheck, @"label": @"Enable automatic updates", @"key": @"blocklist-updates-enabled"},
      ]},
    ]},
    @{@"title": @"Network", @"groups": @[
      @{@"title": @"Incoming Peers", @"rows": @[
        @{@"type": kRowSpin, @"label": @"Port for incoming connections:", @"key": @"peer-port"},
        @{@"type": kRowAction, @"action": @"port", @"button": @"Test Port"},
        @{@"type": kRowCheck, @"label": @"Pick a random port every time Transmission is started", @"key": @"peer-port-random-on-start"},
        @{@"type": kRowCheck, @"label": @"Use UPnP or NAT-PMP port forwarding from my router", @"key": @"port-forwarding-enabled"},
      ]},
      @{@"title": @"Peer Limits", @"rows": @[
        @{@"type": kRowSpin, @"label": @"Maximum peers per torrent:", @"key": @"peer-limit-per-torrent"},
        @{@"type": kRowSpin, @"label": @"Maximum peers overall:", @"key": @"peer-limit-global"},
      ]},
      @{@"title": @"Options", @"rows": @[
        @{@"type": kRowCheck, @"label": @"Enable \u00b5TP for peer connections", @"key": @"utp-enabled"},
        @{@"type": kRowCheck, @"label": @"Use PEX to find more peers", @"key": @"pex-enabled"},
        @{@"type": kRowCheck, @"label": @"Use DHT to find more peers", @"key": @"dht-enabled"},
        @{@"type": kRowCheck, @"label": @"Use Local Peer Discovery to find more peers", @"key": @"lpd-enabled"},
      ]},
      @{@"title": @"Default Public Trackers", @"rows": @[
        @{@"type": kRowTrackers, @"key": @"default-trackers"},
      ]},
    ]},
    @{@"title": @"Desktop", @"groups": @[
      @{@"title": @"Desktop", @"rows": @[
        @{@"type": kRowCheck, @"label": @"Show Transmission icon in the notification area", @"key": @"show-notification-area-icon"},
        @{@"type": kRowCheck, @"label": @"Start minimized in notification area", @"key": @"start-minimized"},
      ]},
      @{@"title": @"Notification", @"rows": @[
        @{@"type": kRowCheck, @"label": @"Show a notification when torrents are added", @"key": @"torrent-added-notification-enabled"},
        @{@"type": kRowCheck, @"label": @"Show a notification when torrents finish", @"key": @"torrent-complete-notification-enabled"},
        @{@"type": kRowCheck, @"label": @"Play a sound when torrents finish", @"key": @"torrent-complete-sound-enabled"},
      ]},
    ]},
    @{@"title": @"Remote", @"groups": @[
      @{@"title": @"Remote Control", @"rows": @[
        @{@"type": kRowCheck, @"label": @"Allow remote access", @"key": @"rpc-enabled"},
        @{@"type": kRowAction, @"action": @"webClient", @"button": @"Open web client", @"enabledBy": @"rpc-enabled"},
        @{@"type": kRowSpin, @"label": @"HTTP port:", @"key": @"rpc-port", @"enabledBy": @"rpc-enabled"},
        @{@"type": kRowCheck, @"label": @"Use authentication", @"key": @"rpc-authentication-required", @"enabledBy": @"rpc-enabled"},
        @{@"type": kRowText, @"label": @"Username:", @"key": @"rpc-username", @"enabledBy": @"rpc-authentication-required"},
        @{@"type": kRowText, @"label": @"Password:", @"key": @"rpc-password", @"enabledBy": @"rpc-authentication-required", @"secure": @YES},
        @{@"type": kRowCheckText, @"label": @"Only allow these IP addresses:", @"key": @"rpc-whitelist-enabled", @"textKey": @"rpc-whitelist"},
      ]},
    ]},
  ];
}

- (void)buildTabs
{
  NSView *content = [[self window] contentView];
  NSRect bounds = [content bounds];
  _tabView = [[NSTabView alloc] initWithFrame: NSInsetRect(bounds, 8, 8)];
  [_tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

  for (NSDictionary *tabSpec in [self tabSpecs])
    {
      NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: tabSpec[@"title"]];
      [item setLabel: tabSpec[@"title"]];
      NSView *page = [self pageForGroups: tabSpec[@"groups"]];
      [item setView: page];
      [_tabView addTabViewItem: item];
    }
  [content addSubview: _tabView];
}

/* Stacks the groups top to bottom; each group's height follows its rows. */
- (NSView *)pageForGroups: (NSArray<NSDictionary *> *)groups
{
  CGFloat total = kTabMargin;
  NSMutableArray<NSDictionary *> *placed = [NSMutableArray array];
  for (NSDictionary *group in groups)
    {
      CGFloat height = [self heightForRows: group[@"rows"]] + 2 * kGroupPadding + 18;
      [placed addObject: @{@"group": group, @"height": @(height)}];
      total += height + kRowSpacing;
    }
  NSView *page = [[TorrentFlippedView alloc] initWithFrame: NSMakeRect(0, 0, kWindowWidth - 36, total)];
  CGFloat y = kTabMargin;
  for (NSDictionary *entry in placed)
    {
      CGFloat height = [entry[@"height"] doubleValue];
      NSBox *box = [[NSBox alloc] initWithFrame: NSMakeRect(kTabMargin, y, kWindowWidth - 36 - 2 * kTabMargin, height)];
      [box setTitle: entry[@"group"][@"title"]];
      [box setTitlePosition: NSAtTop];
      [page addSubview: box];
      [self fillBox: box rows: entry[@"group"][@"rows"]];
      y += height + kRowSpacing;
    }
  return page;
}

- (CGFloat)heightForRowType: (NSString *)type
{
  if ([type isEqualToString: kRowTrackers])
    {
      return kTrackersHeight;
    }
  if ([type isEqualToString: kRowCheckText] || [type isEqualToString: kRowCheckPath])
    {
      return kCheckFieldRowHeight;
    }
  return kRowHeight;
}

- (CGFloat)heightForRows: (NSArray<NSDictionary *> *)rows
{
  CGFloat height = 0;
  for (NSDictionary *row in rows)
    {
      height += [self heightForRowType: row[@"type"]] + kRowSpacing;
    }
  return height;
}

- (void)fillBox: (NSBox *)box rows: (NSArray<NSDictionary *> *)rows
{
  NSView *content = [box contentView];
  CGFloat width = NSWidth([content bounds]);
  CGFloat y = NSHeight([content bounds]) - kGroupPadding - 2;
  for (NSDictionary *row in rows)
    {
      CGFloat rowHeight = [self heightForRowType: row[@"type"]];
      y -= rowHeight;
      NSRect frame = NSMakeRect(kGroupPadding, y, width - 2 * kGroupPadding, rowHeight);
      [self addRow: row inView: content frame: frame];
      y -= kRowSpacing;
    }
}

/* Rows with a "key" bind to a libtransmission setting; the row type decides
 * which controls it makes and how they read and write that setting. */
- (void)addRow: (NSDictionary *)row inView: (NSView *)view frame: (NSRect)frame
{
  NSString *type = row[@"type"];
  NSString *label = row[@"label"];
  CGFloat x = NSMinX(frame);
  CGFloat y = NSMinY(frame);
  CGFloat h = NSHeight(frame);
  CGFloat controlX = x + kLabelWidth;
  CGFloat controlWidth = NSWidth(frame) - kLabelWidth;

  if ([type isEqualToString: kRowInfo])
    {
      NSTextField *info = TorrentLabel(label, NSMakeRect(x, y, NSWidth(frame), h));
      [info setFont: [NSFont systemFontOfSize: 11]];
      [view addSubview: info];
      return;
    }
  if ([type isEqualToString: kRowAction])
    {
      [self addAction: row inView: view frame: frame];
      return;
    }
  if ([type isEqualToString: kRowCheck])
    {
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y, NSWidth(frame), h));
      [view addSubview: check];
      [self bindControl: check key: row[@"key"] kind: @"bool" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowCheckSpin])
    {
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y, kLabelWidth, h));
      NSTextField *field = NumberField(NSMakeRect(controlX, y, 90, h));
      NSTextField *suffix = TorrentLabel(row[@"suffix"] ?: @"", NSMakeRect(controlX + 96, y, 120, h));
      [view addSubview: check];
      [view addSubview: field];
      [view addSubview: suffix];
      NSString *kind = row[@"double"] ? @"double" : @"int";
      [self bindControl: check key: row[@"key"] kind: @"bool" enabledBy: nil companion: nil];
      [self bindControl: field key: row[@"spinKey"] kind: kind enabledBy: row[@"key"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowCheckText] || [type isEqualToString: kRowCheckPath])
    {
      /* The check box sits on its own line and the value below it, indented,
       * as the Qt dialog lays out these rows. */
      BOOL pathRow = [type isEqualToString: kRowCheckPath];
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y + h - kRowHeight, NSWidth(frame), kRowHeight));
      [view addSubview: check];
      CGFloat fieldX = x + kGroupPadding;
      CGFloat fieldWidth = NSWidth(frame) - kGroupPadding - (pathRow ? 94 : 0);
      NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX, y, fieldWidth, kRowHeight)];
      [view addSubview: field];
      NSString *valueKey = pathRow ? row[@"pathKey"] : row[@"textKey"];
      [self bindControl: check key: row[@"key"] kind: @"bool" enabledBy: nil companion: nil];
      NSButton *choose = nil;
      if (pathRow)
        {
          choose = TorrentPushButton(@"Choose...", NSMakeRect(NSMaxX(frame) - 88, y, 88, kRowHeight), nil, NULL);
          [view addSubview: choose];
          [choose setTarget: self];
          [choose setAction: @selector(chooseDirectory:)];
        }
      [self bindControl: field key: valueKey kind: @"string" enabledBy: row[@"key"] companion: choose];
      return;
    }
  if ([type isEqualToString: kRowSpin])
    {
      NSTextField *title = TorrentLabel(label, NSMakeRect(x, y, kLabelWidth, h));
      NSTextField *field = NumberField(NSMakeRect(controlX, y, 90, h));
      [view addSubview: title];
      [view addSubview: field];
      if (row[@"suffix"] != nil)
        {
          [view addSubview: TorrentLabel(row[@"suffix"], NSMakeRect(controlX + 96, y, 120, h))];
        }
      [self bindControl: field key: row[@"key"] kind: @"int" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowDouble])
    {
      NSTextField *title = TorrentLabel(label, NSMakeRect(x, y, kLabelWidth, h));
      NSTextField *field = NumberField(NSMakeRect(controlX, y, 90, h));
      [view addSubview: title];
      [view addSubview: field];
      [self bindControl: field key: row[@"key"] kind: @"double" enabledBy: nil companion: nil];
      return;
    }
  if ([type isEqualToString: kRowText])
    {
      NSTextField *title = TorrentLabel(label, NSMakeRect(x, y, kLabelWidth, h));
      NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(controlX, y, controlWidth, h)];
      [view addSubview: title];
      [view addSubview: field];
      [self bindControl: field key: row[@"key"] kind: @"string" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowPath])
    {
      NSTextField *title = TorrentLabel(label, NSMakeRect(x, y, kLabelWidth, h));
      NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(controlX, y, controlWidth - 94, h)];
      NSButton *choose = TorrentPushButton(@"Choose...", NSMakeRect(NSMaxX(frame) - 88, y, 88, h), nil, NULL);
      [view addSubview: title];
      [view addSubview: field];
      [view addSubview: choose];
      [choose setTarget: self];
      [choose setAction: @selector(chooseDirectory:)];
      [self bindControl: field key: row[@"key"] kind: @"string" enabledBy: nil companion: choose];
      return;
    }
  if ([type isEqualToString: kRowPopup])
    {
      NSTextField *title = TorrentLabel(label, NSMakeRect(x, y, kLabelWidth, h));
      NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(controlX, y, controlWidth, h) pullsDown: NO];
      [view addSubview: title];
      [view addSubview: popup];
      [self populatePopup: popup forItems: row[@"items"]];
      [self bindControl: popup key: row[@"key"] kind: @"popup" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowSchedule])
    {
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y, kLabelWidth, h));
      NSTextField *begin = [self timeFieldAt: NSMakeRect(controlX, y, 90, h)];
      NSTextField *to = TorrentLabel(@"to", NSMakeRect(controlX + 96, y, 24, h));
      NSTextField *end = [self timeFieldAt: NSMakeRect(controlX + 124, y, 90, h)];
      [view addSubview: check];
      [view addSubview: begin];
      [view addSubview: to];
      [view addSubview: end];
      [self bindControl: check key: row[@"key"] kind: @"bool" enabledBy: nil companion: nil];
      [self bindControl: begin key: row[@"beginKey"] kind: @"time" enabledBy: row[@"key"] companion: nil];
      [self bindControl: end key: row[@"endKey"] kind: @"time" enabledBy: row[@"key"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowTrackers])
    {
      NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(x + kGroupPadding, y, NSWidth(frame) - 2 * kGroupPadding, h)];
      [scroll setHasVerticalScroller: YES];
      [scroll setBorderType: NSBezelBorder];
      NSTextView *text = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(frame) - 2 * kGroupPadding, h)];
      [scroll setDocumentView: text];
      [view addSubview: scroll];
      TorrentPreferenceBinding *binding = [[TorrentPreferenceBinding alloc] init];
      binding.key = row[@"key"];
      binding.kind = @"text-view";
      binding.control = text;
      [_bindings addObject: binding];
      [[NSNotificationCenter defaultCenter] addObserver: self
                                               selector: @selector(textViewDidEndEditing:)
                                                   name: NSTextDidEndEditingNotification
                                                 object: text];
      return;
    }
  [NSException raise: NSInvalidArgumentException format: @"Torrent: unknown preference row %@", type];
}

#pragma mark - Buttons and status lines

/* A button with the line that tells what came of it. */
- (void)addAction: (NSDictionary *)row inView: (NSView *)view frame: (NSRect)frame
{
  NSString *action = row[@"action"];
  CGFloat x = NSMinX(frame) + kGroupPadding;
  NSTextField *status = TorrentLabel(@"", NSMakeRect(x, NSMinY(frame), NSWidth(frame) - kGroupPadding, NSHeight(frame)));

  if (row[@"button"] != nil)
    {
      NSButton *button = TorrentPushButton(row[@"button"], NSMakeRect(x, NSMinY(frame), 140, NSHeight(frame)), nil, NULL);
      [status setFrame: NSMakeRect(x + 148, NSMinY(frame), NSWidth(frame) - kGroupPadding - 148, NSHeight(frame))];
      [view addSubview: button];
      [button setTarget: self];
      [button setAction: NSSelectorFromString([action stringByAppendingString: @"Clicked:"])];
      if (row[@"enabledBy"] != nil)
        {
          [self bindControl: button key: @"" kind: @"button" enabledBy: row[@"enabledBy"] companion: nil];
          [button setAction: NSSelectorFromString([action stringByAppendingString: @"Clicked:"])];
        }
    }
  [view addSubview: status];
  _statusLines[action] = status;
}

- (void)freeSpaceLineUpdate
{
  long long bytes = [_engine freeSpaceInDirectory: [_engine stringSettingForKey: @"download-dir"]];
  [_statusLines[@"freeSpace"] setStringValue: bytes < 0 ? @""
    : [NSString stringWithFormat: @"%@ free", [TorrentFormat storageString: (unsigned long long)bytes]]];
}

- (void)blocklistLineUpdate
{
  NSInteger rules = [_engine integerSettingForKey: @"blocklist-size"];
  [_statusLines[@"blocklist"] setStringValue:
    [NSString stringWithFormat: @"Blocklist contains %ld rule%@", (long)rules, rules == 1 ? @"" : @"s"]];
}

- (void)portClicked: (id)sender
{
  NSTextField *status = _statusLines[@"port"];
  [status setStringValue: @"Testing..."];
  [sender setEnabled: NO];
  [_engine testPortWithCompletion: ^(BOOL open, NSString *errorText) {
    [sender setEnabled: YES];
    [status setStringValue: errorText != nil ? errorText : (open ? @"Port is open" : @"Port is closed")];
  }];
}

- (void)blocklistClicked: (id)sender
{
  NSTextField *status = _statusLines[@"blocklist"];
  [status setStringValue: @"Getting new blocklist..."];
  [sender setEnabled: NO];
  [_engine updateBlocklistWithCompletion: ^(NSInteger rules, NSString *errorText) {
    [sender setEnabled: YES];
    if (errorText != nil)
      {
        [status setStringValue: errorText];
        return;
      }
    [status setStringValue:
      [NSString stringWithFormat: @"Update succeeded! Blocklist now has %ld rule%@.", (long)rules, rules == 1 ? @"" : @"s"]];
  }];
}

- (void)webClientClicked: (id)sender
{
  NSString *address = [NSString stringWithFormat: @"http://localhost:%ld/",
                        (long)[_engine integerSettingForKey: @"rpc-port"]];
  [[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: address]];
}

/* A date picker shows no value in this GUI library, so the times of day are
 * typed as "HH:mm". */
- (NSTextField *)timeFieldAt: (NSRect)frame
{
  NSTextField *field = [[NSTextField alloc] initWithFrame: frame];
  [field setAlignment: NSTextAlignmentCenter];
  return field;
}

- (void)populatePopup: (NSPopUpButton *)popup forItems: (NSString *)which
{
  if ([which isEqualToString: @"days"])
    {
      [popup addItemWithTitle: @"Every Day"];
      [[popup lastItem] setTag: (1 << 0) | (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 5) | (1 << 6)];
      [popup addItemWithTitle: @"Weekdays"];
      [[popup lastItem] setTag: (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 5)];
      [popup addItemWithTitle: @"Weekends"];
      [[popup lastItem] setTag: (1 << 0) | (1 << 6)];
      [[popup menu] addItem: [NSMenuItem separatorItem]];
      for (NSArray *day in DayOptions())
        {
          [popup addItemWithTitle: day[0]];
          [[popup lastItem] setTag: [day[1] integerValue]];
        }
      return;
    }
  if ([which isEqualToString: @"encryption"])
    {
      [popup addItemWithTitle: @"Allow encryption"];
      [[popup lastItem] setRepresentedObject: @"tolerated"];
      [popup addItemWithTitle: @"Prefer encryption"];
      [[popup lastItem] setRepresentedObject: @"preferred"];
      [popup addItemWithTitle: @"Require encryption"];
      [[popup lastItem] setRepresentedObject: @"required"];
      return;
    }
  [NSException raise: NSInvalidArgumentException format: @"Torrent: unknown popup list %@", which];
}

/* Binds a control to the setting named by key. The companion is the field
 * that belongs to a check box (the number that a limit applies to). */
- (void)bindControl: (NSControl *)control
                key: (NSString *)key
               kind: (NSString *)kind
          enabledBy: (NSString *)enabledBy
          companion: (NSControl *)companion
{
  TorrentPreferenceBinding *binding = [[TorrentPreferenceBinding alloc] init];
  binding.key = key;
  binding.kind = kind;
  binding.control = control;
  binding.companion = companion;
  binding.enabledByKey = enabledBy;
  [_bindings addObject: binding];
  [control setTarget: self];
  [control setAction: @selector(controlChanged:)];
}

#pragma mark - Loading and saving

- (void)loadValues
{
  for (TorrentPreferenceBinding *binding in _bindings)
    {
      NSString *kind = binding.kind;
      if ([kind isEqualToString: @"bool"])
        {
          [(NSButton *)binding.control setState: [_engine boolSettingForKey: binding.key] ? NSOnState : NSOffState];
        }
      else if ([kind isEqualToString: @"int"])
        {
          [binding.control setIntegerValue: [_engine integerSettingForKey: binding.key]];
        }
      else if ([kind isEqualToString: @"double"])
        {
          [binding.control setDoubleValue: [_engine doubleSettingForKey: binding.key]];
        }
      else if ([kind isEqualToString: @"string"])
        {
          [binding.control setStringValue: [_engine stringSettingForKey: binding.key]];
        }
      else if ([kind isEqualToString: @"popup"])
        {
          [self selectPopup: (NSPopUpButton *)binding.control forKey: binding.key];
        }
      else if ([kind isEqualToString: @"time"])
        {
          [binding.control setStringValue: [TorrentFormat timeOfDayString: [_engine integerSettingForKey: binding.key]]];
        }
      else if ([kind isEqualToString: @"text-view"])
        {
          [(NSTextView *)binding.control setString: [_engine stringSettingForKey: binding.key]];
        }
    }
  [self updateEnabledState];
  [self freeSpaceLineUpdate];
  [self blocklistLineUpdate];
}

- (void)selectPopup: (NSPopUpButton *)popup forKey: (NSString *)key
{
  if ([key isEqualToString: @"encryption"])
    {
      NSString *mode = [_engine stringSettingForKey: key];
      for (NSMenuItem *item in [popup itemArray])
        {
          if ([[item representedObject] isEqualToString: mode])
            {
              [popup selectItem: item];
            }
        }
      return;
    }
  NSInteger days = [_engine integerSettingForKey: key];
  for (NSMenuItem *item in [popup itemArray])
    {
      if ([item tag] == days && ![item isSeparatorItem])
        {
          [popup selectItem: item];
        }
    }
}

- (IBAction)controlChanged: (id)sender
{
  for (TorrentPreferenceBinding *binding in _bindings)
    {
      if (binding.control != sender)
        {
          continue;
        }
      [self saveBinding: binding];
    }
  [self updateEnabledState];
  [self freeSpaceLineUpdate];
}

- (void)saveBinding: (TorrentPreferenceBinding *)binding
{
  NSString *kind = binding.kind;
  if ([kind isEqualToString: @"bool"])
    {
      [_engine setBoolSetting: [(NSButton *)binding.control state] == NSOnState forKey: binding.key];
    }
  else if ([kind isEqualToString: @"int"])
    {
      [_engine setIntegerSetting: [binding.control integerValue] forKey: binding.key];
    }
  else if ([kind isEqualToString: @"double"])
    {
      [_engine setDoubleSetting: [binding.control doubleValue] forKey: binding.key];
    }
  else if ([kind isEqualToString: @"string"])
    {
      [_engine setStringSetting: [binding.control stringValue] forKey: binding.key];
    }
  else if ([kind isEqualToString: @"popup"])
    {
      NSPopUpButton *popup = (NSPopUpButton *)binding.control;
      if ([binding.key isEqualToString: @"encryption"])
        {
          [_engine setStringSetting: [[popup selectedItem] representedObject] forKey: binding.key];
        }
      else
        {
          [_engine setIntegerSetting: [[popup selectedItem] tag] forKey: binding.key];
        }
    }
  else if ([kind isEqualToString: @"time"])
    {
      NSInteger minutes = [TorrentFormat minutesFromTimeOfDay: [binding.control stringValue]];
      if (minutes >= 0)
        {
          [_engine setIntegerSetting: minutes forKey: binding.key];
        }
      [binding.control setStringValue: [TorrentFormat timeOfDayString: [_engine integerSettingForKey: binding.key]]];
    }
  else if ([kind isEqualToString: @"text-view"])
    {
      NSString *trackers = [(NSTextView *)binding.control string];
      [_engine setStringSetting: trackers forKey: binding.key];
    }
}

- (void)textViewDidEndEditing: (NSNotification *)notification
{
  for (TorrentPreferenceBinding *binding in _bindings)
    {
      if (binding.control == [notification object])
        {
          [self saveBinding: binding];
        }
    }
}

/* Choose... shows a folder panel and writes the chosen folder to the field
 * the button belongs to, then saves it like any typed value. */
- (void)chooseDirectory: (id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setCanChooseFiles: NO];
  [panel setCanChooseDirectories: YES];
  [panel setAllowsMultipleSelection: NO];
  if ([panel runModal] != NSModalResponseOK)
    {
      return;
    }
  for (TorrentPreferenceBinding *binding in _bindings)
    {
      if (binding.companion != sender)
        {
          continue;
        }
      [(NSControl *)binding.control setStringValue: [[[panel URLs] firstObject] path]];
      [self saveBinding: binding];
    }
}

/* A control whose enabling setting is off is greyed out, as in the Qt dialog. */
- (void)updateEnabledState
{
  for (TorrentPreferenceBinding *binding in _bindings)
    {
      if (binding.enabledByKey == nil || binding.control == nil)
        {
          continue;
        }
      BOOL enabled = [_engine boolSettingForKey: binding.enabledByKey];
      /* A remote program cannot change how it is reached. */
      if ([binding.enabledByKey hasPrefix: @"rpc-"] && [_engine remoteName] != nil)
        {
          enabled = NO;
        }
      [binding.control setEnabled: enabled];
    }
}

@end
