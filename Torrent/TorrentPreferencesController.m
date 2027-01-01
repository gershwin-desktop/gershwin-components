/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentPreferencesController.h"
#import "TorrentFormat.h"
#import "TorrentSession.h"
#import "TorrentIcons.h"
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

/* The measures of the desktop's AppearanceMetrics.h. */
static const CGFloat kSideMargin = 24;
static const CGFloat kTopMargin = 15;
static const CGFloat kBottomMargin = 20;
static const CGFloat kLabelGap = 8;
static const CGFloat kRowSpacing = 8;
static const CGFloat kSectionSpacing = 20;
static const CGFloat kFieldHeight = 22;
static const CGFloat kButtonHeight = 20;
static const CGFloat kButtonWidth = 100;
static const CGFloat kButtonSpacing = 12;
static const CGFloat kCheckHeight = 18;
static const CGFloat kTextHeight = 17;
static const CGFloat kCheckIndent = 22;
static const CGFloat kTabViewInset = 8;

static const CGFloat kContentWidth = 420;
static const CGFloat kNumberWidth = 70;
static const CGFloat kTrackersHeight = 110;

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
  /* Ports and counts read as plain numbers. */
  [formatter setUsesGroupingSeparator: NO];
  [field setFormatter: formatter];
  return field;
}

static CGFloat TextWidth(NSString *text)
{
  NSDictionary *attributes = @{NSFontAttributeName: [NSFont systemFontOfSize: [NSFont systemFontSize]]};
  /* The cell keeps a small margin on both sides of the text. */
  return ceil([text sizeWithAttributes: attributes].width) + 6;
}

/* A label whose text sits on the baseline of a field in the same row. */
static NSTextField *RowLabel(NSString *text, CGFloat x, CGFloat y, CGFloat width)
{
  return TorrentLabel(text, NSMakeRect(x, y + (kFieldHeight - kTextHeight) / 2, width, kTextHeight));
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
  NSMutableDictionary<NSString *, NSValue *> *_pageSizes;
  CGFloat _sectionWidth;
  /* Where the fields of the tab being built start, so that they line up. */
  CGFloat _labelWidth;
  NSMutableDictionary<NSString *, NSTextField *> *_statusLines;
}

- (instancetype)initWithSession: (id<TorrentSession>)engine
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(120, 120, 600, 400)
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
  _pageSizes = [NSMutableDictionary dictionary];
  [window setTitle: @"Preferences"];
  [self buildTabs];
  [self loadValues];
  return self;
}

- (NSControl *)controlForKey: (NSString *)key
{
  for (TorrentPreferenceBinding *binding in _bindings)
    {
      if ([binding.key isEqualToString: key])
        {
          return binding.control;
        }
    }
  return nil;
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
        @{@"type": kRowInfo, @"label": @"Override normal speed limits manually or at scheduled times", @"icon": @"turtle"},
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
        @{@"type": kRowCheck, @"label": @"Pick a random port every time Torrent is started", @"key": @"peer-port-random-on-start"},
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
        @{@"type": kRowCheck, @"label": @"Show Torrent icon in the notification area", @"key": @"show-notification-area-icon"},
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
  _tabView = [[NSTabView alloc] initWithFrame: NSInsetRect([content bounds], kTabViewInset, kTabViewInset)];
  [_tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

  NSArray<NSDictionary *> *tabSpecs = [self tabSpecs];
  _sectionWidth = 0;
  for (NSDictionary *tabSpec in tabSpecs)
    {
      for (NSDictionary *group in tabSpec[@"groups"])
        {
          _sectionWidth = MAX(_sectionWidth, TextWidth([group[@"title"] stringByAppendingString: @":"]));
        }
    }
  for (NSDictionary *tabSpec in tabSpecs)
    {
      NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: tabSpec[@"title"]];
      [item setLabel: tabSpec[@"title"]];
      NSView *page = [self pageForGroups: tabSpec[@"groups"]];
      _pageSizes[tabSpec[@"title"]] = [NSValue valueWithSize: [page frame].size];
      [item setView: page];
      [_tabView addTabViewItem: item];
    }
  [content addSubview: _tabView];
  [_tabView setDelegate: (id)self];
  [self fitWindowToItem: [_tabView selectedTabViewItem]];
}

/* The window is as tall as the shown tab needs, with its title bar staying put. */
- (void)fitWindowToItem: (NSTabViewItem *)item
{
  NSRect outer = [_tabView frame];
  NSRect inner = [_tabView contentRect];
  NSSize page = [_pageSizes[[item identifier]] sizeValue];
  NSSize size = NSMakeSize(page.width + NSWidth(outer) - NSWidth(inner) + 2 * kTabViewInset,
                           page.height + NSHeight(outer) - NSHeight(inner) + 2 * kTabViewInset);
  NSWindow *window = [self window];
  NSRect frame = [window frameRectForContentRect: (NSRect){NSZeroPoint, size}];
  frame.origin.x = NSMinX([window frame]);
  frame.origin.y = NSMaxY([window frame]) - NSHeight(frame);
  [window setFrame: frame display: YES];
}

- (void)tabView: (NSTabView *)tabView didSelectTabViewItem: (NSTabViewItem *)item
{
  [self fitWindowToItem: item];
}

/* The fields of a section line up after its widest label. */
- (CGFloat)labelWidthForRows: (NSArray<NSDictionary *> *)rows
{
  CGFloat width = 0;
  for (NSDictionary *row in rows)
    {
      NSString *type = row[@"type"];
      if ([type isEqualToString: kRowCheckSpin] || [type isEqualToString: kRowSchedule])
        {
          width = MAX(width, kCheckIndent + TextWidth(row[@"label"]));
        }
      else if ([type isEqualToString: kRowSpin] || [type isEqualToString: kRowText]
               || [type isEqualToString: kRowPath] || [type isEqualToString: kRowPopup])
        {
          width = MAX(width, TextWidth(row[@"label"]));
        }
    }
  return width;
}

/* Each group is a section: its name at the left, its rows in the column beside it. */
- (NSView *)pageForGroups: (NSArray<NSDictionary *> *)groups
{
  CGFloat width = 2 * kSideMargin + _sectionWidth + kLabelGap + kContentWidth;
  NSView *page = [[TorrentFlippedView alloc] initWithFrame: NSMakeRect(0, 0, width, 10)];
  CGFloat x = kSideMargin + _sectionWidth + kLabelGap;
  CGFloat y = kTopMargin;
  for (NSDictionary *group in groups)
    {
      NSString *title = [group[@"title"] stringByAppendingString: @":"];
      NSArray<NSDictionary *> *rows = group[@"rows"];
      _labelWidth = [self labelWidthForRows: rows];
      /* On the text of the first row, whatever its height is. */
      CGFloat first = MIN([self heightForRow: rows.firstObject], kFieldHeight);
      NSTextField *section = TorrentLabel(title,
        NSMakeRect(kSideMargin, y + (first - kTextHeight) / 2, _sectionWidth, kTextHeight));
      [section setAlignment: NSTextAlignmentRight];
      [page addSubview: section];
      for (NSDictionary *row in rows)
        {
          CGFloat height = [self heightForRow: row];
          [self addRow: row inView: page frame: NSMakeRect(x, y, kContentWidth, height)];
          y += height + kRowSpacing;
        }
      y += kSectionSpacing - kRowSpacing;
    }
  CGFloat height = y - kSectionSpacing + kBottomMargin;
  [page setFrameSize: NSMakeSize(width, height)];
  return page;
}

- (CGFloat)heightForRow: (NSDictionary *)row
{
  NSString *type = row[@"type"];
  if ([type isEqualToString: kRowTrackers])
    {
      return kTrackersHeight;
    }
  if ([type isEqualToString: kRowCheckText] || [type isEqualToString: kRowCheckPath])
    {
      return kCheckHeight + kRowSpacing + kFieldHeight;
    }
  if ([type isEqualToString: kRowCheck])
    {
      return kCheckHeight;
    }
  if ([type isEqualToString: kRowInfo])
    {
      return kFieldHeight;
    }
  if ([type isEqualToString: kRowAction])
    {
      return row[@"button"] != nil ? kButtonHeight : kTextHeight;
    }
  return kFieldHeight;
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
  CGFloat controlX = x + _labelWidth + kLabelGap;
  CGFloat controlWidth = NSWidth(frame) - _labelWidth - kLabelGap;
  CGFloat suffixX = controlX + kNumberWidth + kLabelGap;

  if ([type isEqualToString: kRowInfo])
    {
      CGFloat indent = 0;
      if (row[@"icon"] != nil)
        {
          NSImageView *picture = [[NSImageView alloc] initWithFrame: NSMakeRect(x, y, 20, h)];
          [picture setImage: [TorrentIcons imageNamed: row[@"icon"] size: 20]];
          [view addSubview: picture];
          indent = 20 + kLabelGap;
        }
      NSTextField *info = RowLabel(label, x + indent, y, NSWidth(frame) - indent);
      [info setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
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
      NSButton *check = TorrentCheckBox(label, frame);
      [view addSubview: check];
      [self bindControl: check key: row[@"key"] kind: @"bool" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowCheckSpin])
    {
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y + (h - kCheckHeight) / 2, _labelWidth, kCheckHeight));
      NSTextField *field = NumberField(NSMakeRect(controlX, y, kNumberWidth, h));
      [view addSubview: check];
      [view addSubview: field];
      [view addSubview: RowLabel(row[@"suffix"] ?: @"", suffixX, y, NSMaxX(frame) - suffixX)];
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
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y, NSWidth(frame), kCheckHeight));
      [view addSubview: check];
      CGFloat fieldY = y + kCheckHeight + kRowSpacing;
      CGFloat fieldWidth = NSWidth(frame) - kCheckIndent - (pathRow ? kButtonWidth + kButtonSpacing : 0);
      NSTextField *field = [[NSTextField alloc] initWithFrame:
        NSMakeRect(x + kCheckIndent, fieldY, fieldWidth, kFieldHeight)];
      [view addSubview: field];
      NSString *valueKey = pathRow ? row[@"pathKey"] : row[@"textKey"];
      [self bindControl: check key: row[@"key"] kind: @"bool" enabledBy: nil companion: nil];
      NSButton *choose = nil;
      if (pathRow)
        {
          choose = [self chooseButtonAtX: NSMaxX(frame) - kButtonWidth y: fieldY];
          [view addSubview: choose];
        }
      [self bindControl: field key: valueKey kind: @"string" enabledBy: row[@"key"] companion: choose];
      return;
    }
  if ([type isEqualToString: kRowSpin] || [type isEqualToString: kRowDouble])
    {
      NSTextField *field = NumberField(NSMakeRect(controlX, y, kNumberWidth, h));
      [view addSubview: RowLabel(label, x, y, _labelWidth)];
      [view addSubview: field];
      if (row[@"suffix"] != nil)
        {
          [view addSubview: RowLabel(row[@"suffix"], suffixX, y, NSMaxX(frame) - suffixX)];
        }
      NSString *kind = [type isEqualToString: kRowDouble] ? @"double" : @"int";
      [self bindControl: field key: row[@"key"] kind: kind enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowText])
    {
      NSRect fieldFrame = NSMakeRect(controlX, y, controlWidth, h);
      NSTextField *field = row[@"secure"] != nil ? [[NSSecureTextField alloc] initWithFrame: fieldFrame]
                                                 : [[NSTextField alloc] initWithFrame: fieldFrame];
      [view addSubview: RowLabel(label, x, y, _labelWidth)];
      [view addSubview: field];
      [self bindControl: field key: row[@"key"] kind: @"string" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowPath])
    {
      NSTextField *field = [[NSTextField alloc] initWithFrame:
        NSMakeRect(controlX, y, controlWidth - kButtonWidth - kButtonSpacing, h)];
      NSButton *choose = [self chooseButtonAtX: NSMaxX(frame) - kButtonWidth y: y];
      [view addSubview: RowLabel(label, x, y, _labelWidth)];
      [view addSubview: field];
      [view addSubview: choose];
      [self bindControl: field key: row[@"key"] kind: @"string" enabledBy: nil companion: choose];
      return;
    }
  if ([type isEqualToString: kRowPopup])
    {
      NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(controlX, y, MIN(controlWidth, 200), h) pullsDown: NO];
      [view addSubview: RowLabel(label, x, y, _labelWidth)];
      [view addSubview: popup];
      [self populatePopup: popup forItems: row[@"items"]];
      [self bindControl: popup key: row[@"key"] kind: @"popup" enabledBy: row[@"enabledBy"] companion: nil];
      return;
    }
  if ([type isEqualToString: kRowSchedule])
    {
      NSButton *check = TorrentCheckBox(label, NSMakeRect(x, y + (h - kCheckHeight) / 2, _labelWidth, kCheckHeight));
      NSTextField *begin = [self timeFieldAt: NSMakeRect(controlX, y, kNumberWidth, h)];
      NSTextField *to = RowLabel(@"to", suffixX, y, TextWidth(@"to"));
      NSTextField *end = [self timeFieldAt:
        NSMakeRect(suffixX + TextWidth(@"to") + kLabelGap, y, kNumberWidth, h)];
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
      NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: frame];
      [scroll setHasVerticalScroller: YES];
      [scroll setBorderType: NSBezelBorder];
      NSTextView *text = [[NSTextView alloc] initWithFrame: [[scroll contentView] bounds]];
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

- (NSButton *)chooseButtonAtX: (CGFloat)x y: (CGFloat)y
{
  NSButton *choose = TorrentPushButton(@"Choose...",
    NSMakeRect(x, y + (kFieldHeight - kButtonHeight) / 2, kButtonWidth, kButtonHeight),
    self, @selector(chooseDirectory:));
  return choose;
}

#pragma mark - Buttons and status lines

/* A button with the line that tells what came of it. */
- (void)addAction: (NSDictionary *)row inView: (NSView *)view frame: (NSRect)frame
{
  NSString *action = row[@"action"];
  CGFloat x = NSMinX(frame);
  /* The lines under a check box or field belong to it. */
  NSString *anchor = row[@"button"] == nil ? @"" : row[@"button"];
  NSRect statusFrame = frame;

  if (anchor.length > 0)
    {
      CGFloat width = MAX(kButtonWidth, TextWidth(anchor) + 32);
      NSButton *button = TorrentPushButton(anchor, NSMakeRect(x, NSMinY(frame), width, kButtonHeight), nil, NULL);
      statusFrame = NSMakeRect(x + width + kButtonSpacing, NSMinY(frame) + (kButtonHeight - kTextHeight) / 2,
                               NSWidth(frame) - width - kButtonSpacing, kTextHeight);
      [view addSubview: button];
      if (row[@"enabledBy"] != nil)
        {
          [self bindControl: button key: @"" kind: @"button" enabledBy: row[@"enabledBy"] companion: nil];
        }
      [button setTarget: self];
      [button setAction: NSSelectorFromString([action stringByAppendingString: @"Clicked:"])];
    }
  NSTextField *status = TorrentLabel(@"", statusFrame);
  [status setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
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
          /* The engine keeps only a hash of a password, which is of no use to show. */
          [binding.control setStringValue: [binding.control isKindOfClass: [NSSecureTextField class]]
            ? @"" : [_engine stringSettingForKey: binding.key]];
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
      /* An empty password field means the password stays as it is. */
      if ([binding.control isKindOfClass: [NSSecureTextField class]] && [[binding.control stringValue] length] == 0)
        {
          return;
        }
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
