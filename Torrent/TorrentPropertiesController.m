/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TorrentPropertiesController.h"
#import "TorrentDetails.h"
#import "TorrentFileTreeView.h"
#import "TorrentFormat.h"
#import "TorrentInfoText.h"
#import "TorrentItem.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

static const CGFloat kWidth = 640;
static const CGFloat kHeight = 520;
static NSString *const kShowMoreKey = @"show-tracker-scrapes";
static NSString *const kShowBackupKey = @"show-backup-trackers";

@interface TorrentPropertiesController () <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation TorrentPropertiesController
{
  id<TorrentSession> _session;
  NSArray<NSNumber *> *_ids;
  NSArray<TorrentDetails *> *_details;
  BOOL _busy;

  NSMutableDictionary<NSString *, NSTextField *> *_info;
  NSTextField *_labels;
  NSTextView *_comment;

  NSTableView *_peers;
  NSArray<TorrentPeer *> *_peerRows;

  NSTableView *_trackers;
  NSArray<TorrentTracker *> *_trackerRows;
  NSButton *_showMore;
  NSButton *_showBackup;
  NSButton *_addTracker;
  NSButton *_editTracker;
  NSButton *_removeTracker;

  TorrentFileTreeView *_files;
  NSNumber *_filesTorrent;

  NSButton *_honor;
  NSButton *_downloadLimited;
  NSTextField *_downloadLimit;
  NSButton *_uploadLimited;
  NSTextField *_uploadLimit;
  NSPopUpButton *_priority;
  NSPopUpButton *_ratioMode;
  NSTextField *_ratio;
  NSPopUpButton *_idleMode;
  NSTextField *_idle;
  NSTextField *_peerLimit;
}

- (instancetype)initWithSession: (id<TorrentSession>)session
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(160, 120, kWidth, kHeight)
              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                backing: NSBackingStoreBuffered
                  defer: NO];
  self = [super initWithWindow: window];
  if (self == nil)
    {
      return nil;
    }
  _session = session;
  _ids = @[];
  _details = @[];
  _info = [NSMutableDictionary dictionary];
  [window setTitle: @"Properties"];
  [window setMinSize: NSMakeSize(560, 440)];

  NSTabView *tabs = [[NSTabView alloc] initWithFrame: NSMakeRect(8, 48, kWidth - 16, kHeight - 56)];
  [tabs setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  NSArray *pages = @[
    @[@"Information", [self informationPage]],
    @[@"Peers", [self peersPage]],
    @[@"Tracker", [self trackerPage]],
    @[@"Files", [self filesPage]],
    @[@"Options", [self optionsPage]],
  ];
  for (NSArray *page in pages)
    {
      NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: page[0]];
      [item setLabel: page[0]];
      [item setView: page[1]];
      [tabs addTabViewItem: item];
    }
  [[window contentView] addSubview: tabs];
  NSButton *close = TorrentPushButton(@"Close", NSMakeRect(kWidth - 112, 12, 96, 24), window, @selector(performClose:));
  [close setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
  [[window contentView] addSubview: close];
  /* Not one of the selectable values, which would show highlighted. */
  [window setInitialFirstResponder: close];
  return self;
}

static NSView *Page(void)
{
  NSView *page = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, kWidth - 40, kHeight - 100)];
  [page setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  return page;
}

#pragma mark - Information

- (void)addInfoRow: (NSString *)key title: (NSString *)title to: (NSView *)view y: (CGFloat)y width: (CGFloat)width
{
  [view addSubview: TorrentLabel(title, NSMakeRect(8, y, 110, 18))];
  NSTextField *value = TorrentLabel(@"", NSMakeRect(122, y, width - 130, 18));
  [value setSelectable: YES];
  [value setAutoresizingMask: NSViewWidthSizable];
  [view addSubview: value];
  _info[key] = value;
}

- (NSView *)informationPage
{
  NSView *page = Page();
  CGFloat width = NSWidth([page frame]);
  CGFloat top = NSHeight([page frame]);

  NSTextField *activity = TorrentLabel(@"Activity", NSMakeRect(8, top - 24, 200, 18));
  NSTextField *details = TorrentLabel(@"Details", NSMakeRect(8, top - 228, 200, 18));
  for (NSTextField *heading in @[activity, details])
    {
      [heading setFont: [NSFont boldSystemFontOfSize: [NSFont systemFontSize]]];
      [heading setAutoresizingMask: NSViewMinYMargin];
      [page addSubview: heading];
    }
  NSArray *rows = @[
    @[@"have", @"Have:"], @[@"availability", @"Availability:"], @[@"uploaded", @"Uploaded:"],
    @[@"downloaded", @"Downloaded:"], @[@"state", @"State:"], @[@"running", @"Running time:"],
    @[@"remaining", @"Remaining time:"], @[@"activity", @"Last activity:"], @[@"error", @"Error:"],
  ];
  CGFloat y = top - 46;
  for (NSArray *row in rows)
    {
      [self addInfoRow: row[0] title: row[1] to: page y: y width: width];
      y -= 20;
    }
  rows = @[
    @[@"size", @"Size:"], @[@"location", @"Location:"], @[@"hash", @"Hash:"], @[@"privacy", @"Privacy:"],
    @[@"origin", @"Origin:"], @[@"added", @"Added:"],
  ];
  y = top - 250;
  for (NSArray *row in rows)
    {
      [self addInfoRow: row[0] title: row[1] to: page y: y width: width];
      y -= 20;
    }
  [page addSubview: TorrentLabel(@"Labels:", NSMakeRect(8, y, 110, 20))];
  _labels = TorrentField(NSMakeRect(122, y, width - 130, 22));
  [_labels setAutoresizingMask: NSViewWidthSizable];
  [_labels setTarget: self];
  [_labels setAction: @selector(labelsChanged:)];
  [page addSubview: _labels];

  [page addSubview: TorrentLabel(@"Comment:", NSMakeRect(8, y - 24, 110, 18))];
  /* The rows stay with the top edge; the comment below takes the rest. */
  for (NSView *view in [page subviews])
    {
      [view setAutoresizingMask: [view autoresizingMask] | NSViewMinYMargin];
    }
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(122, 6, width - 130, y - 12)];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  _comment = [[NSTextView alloc] initWithFrame: [[scroll contentView] bounds]];
  [_comment setEditable: NO];
  [_comment setAutoresizingMask: NSViewWidthSizable];
  [scroll setDocumentView: _comment];
  [page addSubview: scroll];
  return page;
}

- (void)labelsChanged: (id)sender
{
  NSMutableArray<NSString *> *labels = [NSMutableArray array];
  for (NSString *part in [[_labels stringValue] componentsSeparatedByString: @","])
    {
      NSString *label = [part stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if (label.length > 0)
        {
          [labels addObject: label];
        }
    }
  [_session setTorrentOption: @"labels" value: labels forTorrents: _ids];
}

#pragma mark - Peers

- (NSScrollView *)tableWithColumns: (NSArray *)columns frame: (NSRect)frame table: (NSTableView * __strong *)table
{
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: frame];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  [scroll setHasHorizontalScroller: YES];
  [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  NSTableView *view = [[NSTableView alloc] initWithFrame: [[scroll contentView] bounds]];
  for (NSArray *spec in columns)
    {
      NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: spec[0]];
      [[column headerCell] setStringValue: spec[1]];
      [column setWidth: [spec[2] doubleValue]];
      [column setEditable: NO];
      [view addTableColumn: column];
    }
  [view setUsesAlternatingRowBackgroundColors: YES];
  [view setDataSource: self];
  [view setDelegate: self];
  [scroll setDocumentView: view];
  *table = view;
  return scroll;
}

- (NSView *)peersPage
{
  NSView *page = Page();
  NSTableView *table = nil;
  [page addSubview: [self tableWithColumns: @[
    @[@"lock", @"", @22], @[@"up", @"Up", @70], @[@"down", @"Down", @70], @[@"percent", @"%", @44],
    @[@"flags", @"Status", @60], @[@"address", @"Address", @150], @[@"client", @"Client", @130]]
                                      frame: NSInsetRect([page bounds], 6, 6)
                                      table: &table]];
  _peers = table;
  return page;
}

#pragma mark - Tracker

- (NSView *)trackerPage
{
  NSView *page = Page();
  CGFloat width = NSWidth([page frame]);
  CGFloat height = NSHeight([page frame]);
  NSTableView *table = nil;
  [page addSubview: [self tableWithColumns: @[@[@"tracker", @"Tracker", @(width - 140)]]
                                      frame: NSMakeRect(6, 66, width - 118, height - 72)
                                      table: &table]];
  _trackers = table;
  [_trackers setRowHeight: 76];
  [_trackers setHeaderView: nil];
  [[_trackers tableColumns][0] setResizingMask: NSTableColumnAutoresizingMask];

  _addTracker = TorrentPushButton(@"Add", NSMakeRect(width - 104, height - 32, 96, 24), self, @selector(addTracker:));
  _editTracker = TorrentPushButton(@"Edit", NSMakeRect(width - 104, height - 62, 96, 24), self, @selector(editTrackers:));
  _removeTracker = TorrentPushButton(@"Remove", NSMakeRect(width - 104, height - 92, 96, 24), self, @selector(removeTracker:));
  for (NSButton *button in @[_addTracker, _editTracker, _removeTracker])
    {
      [button setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
      [page addSubview: button];
    }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  _showMore = TorrentCheckBox(@"Show more details", NSMakeRect(8, 34, 260, 22));
  _showBackup = TorrentCheckBox(@"Show backup trackers", NSMakeRect(8, 10, 260, 22));
  [_showMore setState: [defaults boolForKey: kShowMoreKey] ? NSOnState : NSOffState];
  [_showBackup setState: [defaults boolForKey: kShowBackupKey] ? NSOnState : NSOffState];
  for (NSButton *box in @[_showMore, _showBackup])
    {
      [box setTarget: self];
      [box setAction: @selector(trackerViewChanged:)];
      [page addSubview: box];
    }
  return page;
}

- (void)trackerViewChanged: (id)sender
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setBool: [_showMore state] == NSOnState forKey: kShowMoreKey];
  [defaults setBool: [_showBackup state] == NSOnState forKey: kShowBackupKey];
  [self showDetails];
}

- (void)writeTrackerList: (NSString *)list
{
  [_session setTorrentOption: @"trackerList" value: list forTorrents: _ids];
  [self refresh];
}

/* A text area for announce addresses; nil when canceled. */
static NSString *AskForTrackers(NSString *title, NSString *explanation, NSString *text)
{
  NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 460, 200)];
  [content addSubview: TorrentLabel(explanation, NSMakeRect(16, 158, 428, 36))];
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(16, 8, 428, 146)];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  NSTextView *view = [[NSTextView alloc] initWithFrame: [[scroll contentView] bounds]];
  [view setAutoresizingMask: NSViewWidthSizable];
  [view setString: text];
  [scroll setDocumentView: view];
  [content addSubview: scroll];
  return TorrentRunDialog(title, content, @"OK") ? [view string] : nil;
}

- (void)addTracker: (id)sender
{
  NSString *added = AskForTrackers(@"Add URL", @"Add tracker announce URLs, one per line:", @"");
  if (added.length == 0)
    {
      return;
    }
  NSString *current = _details.firstObject.trackerList;
  /* A blank line starts a new tier: the new addresses are all primary. */
  [self writeTrackerList: current.length > 0
    ? [NSString stringWithFormat: @"%@\n%@", current, added] : added];
}

- (void)editTrackers: (id)sender
{
  NSString *list = AskForTrackers(@"Edit Trackers",
    @"To add a backup URL add it on the next line after the primary URL.\nTo add another primary URL, add it after a blank line.",
    _details.firstObject.trackerList ?: @"");
  if (list != nil)
    {
      [self writeTrackerList: list];
    }
}

- (void)removeTracker: (id)sender
{
  NSInteger row = [_trackers selectedRow];
  if (row < 0 || (NSUInteger)row >= _trackerRows.count)
    {
      return;
    }
  NSString *announce = _trackerRows[(NSUInteger)row].announce;
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  for (NSString *line in [_details.firstObject.trackerList componentsSeparatedByString: @"\n"])
    {
      if (![line isEqualToString: announce])
        {
          [lines addObject: line];
        }
    }
  [self writeTrackerList: [lines componentsJoinedByString: @"\n"]];
}

#pragma mark - Files

- (NSView *)filesPage
{
  NSView *page = Page();
  _files = [[TorrentFileTreeView alloc] initWithFrame: NSInsetRect([page bounds], 6, 6) showProgress: YES];
  [_files setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [page addSubview: _files];

  __weak TorrentPropertiesController *weakSelf = self;
  _files.wantedChanged = ^(NSIndexSet *files, BOOL wanted) {
    [weakSelf filesSet: files wanted: wanted];
  };
  _files.priorityChanged = ^(NSIndexSet *files, TorrentPriority priority) {
    [weakSelf filesSet: files priority: priority];
  };
  _files.renamed = ^(NSString *path, NSString *name) {
    [weakSelf renamePath: path to: name];
  };
  return page;
}

- (void)filesSet: (NSIndexSet *)files wanted: (BOOL)wanted
{
  [_session setFiles: files wanted: wanted ofTorrent: [_filesTorrent integerValue]];
}

- (void)filesSet: (NSIndexSet *)files priority: (TorrentPriority)priority
{
  [_session setFiles: files priority: priority ofTorrent: [_filesTorrent integerValue]];
}

- (void)renamePath: (NSString *)path to: (NSString *)name
{
  [_session renamePath: path ofTorrent: [_filesTorrent integerValue] to: name];
}

#pragma mark - Options

- (NSBox *)box: (NSString *)title frame: (NSRect)frame
{
  NSBox *box = [[NSBox alloc] initWithFrame: frame];
  [box setTitle: title];
  [box setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  return box;
}

- (NSView *)optionsPage
{
  NSView *page = Page();
  CGFloat width = NSWidth([page frame]);
  CGFloat top = NSHeight([page frame]);

  NSBox *speed = [self box: @"Speed" frame: NSMakeRect(6, top - 158, width - 12, 150)];
  NSView *view = [speed contentView];
  _honor = TorrentCheckBox(@"Honor global limits", NSMakeRect(8, 92, 260, 22));
  _downloadLimited = TorrentCheckBox(@"Limit download speed (kB/s):", NSMakeRect(8, 66, 260, 22));
  _downloadLimit = TorrentField(NSMakeRect(272, 66, 90, 22));
  _uploadLimited = TorrentCheckBox(@"Limit upload speed (kB/s):", NSMakeRect(8, 40, 260, 22));
  _uploadLimit = TorrentField(NSMakeRect(272, 40, 90, 22));
  [view addSubview: TorrentLabel(@"Torrent priority:", NSMakeRect(8, 12, 200, 20))];
  _priority = TorrentPopUp(NSMakeRect(272, 10, 120, 24), @[@"Low", @"Normal", @"High"]);
  for (NSView *control in @[_honor, _downloadLimited, _downloadLimit, _uploadLimited, _uploadLimit, _priority])
    {
      [view addSubview: control];
    }
  [page addSubview: speed];

  NSBox *seeding = [self box: @"Seeding Limits" frame: NSMakeRect(6, top - 266, width - 12, 102)];
  view = [seeding contentView];
  [view addSubview: TorrentLabel(@"Ratio:", NSMakeRect(8, 44, 100, 20))];
  _ratioMode = TorrentPopUp(NSMakeRect(112, 42, 250, 24), @[@"Use Global Settings", @"Stop seeding at ratio:",
                                                            @"Seed regardless of ratio"]);
  _ratio = TorrentField(NSMakeRect(372, 43, 80, 22));
  [view addSubview: TorrentLabel(@"Idle:", NSMakeRect(8, 14, 100, 20))];
  _idleMode = TorrentPopUp(NSMakeRect(112, 12, 250, 24), @[@"Use Global Settings", @"Stop seeding if idle for (minutes):",
                                                           @"Seed regardless of activity"]);
  _idle = TorrentField(NSMakeRect(372, 13, 80, 22));
  for (NSView *control in @[_ratioMode, _ratio, _idleMode, _idle])
    {
      [view addSubview: control];
    }
  [page addSubview: seeding];

  NSBox *peers = [self box: @"Peer Connections" frame: NSMakeRect(6, top - 334, width - 12, 62)];
  view = [peers contentView];
  [view addSubview: TorrentLabel(@"Maximum peers:", NSMakeRect(8, 8, 200, 20))];
  _peerLimit = TorrentField(NSMakeRect(272, 8, 90, 22));
  [view addSubview: _peerLimit];
  [page addSubview: peers];

  for (NSControl *control in @[_honor, _downloadLimited, _downloadLimit, _uploadLimited, _uploadLimit,
                               _priority, _ratioMode, _ratio, _idleMode, _idle, _peerLimit])
    {
      [control setTarget: self];
      [control setAction: @selector(optionChanged:)];
    }
  return page;
}

- (void)optionChanged: (id)sender
{
  NSString *key = nil;
  id value = nil;

  if (sender == _honor)
    {
      key = @"honorsSessionLimits";
      value = [NSNumber numberWithBool: [_honor state] == NSOnState];
    }
  else if (sender == _downloadLimited)
    {
      key = @"downloadLimited";
      value = [NSNumber numberWithBool: [_downloadLimited state] == NSOnState];
    }
  else if (sender == _downloadLimit)
    {
      key = @"downloadLimit";
      value = @([_downloadLimit integerValue]);
    }
  else if (sender == _uploadLimited)
    {
      key = @"uploadLimited";
      value = [NSNumber numberWithBool: [_uploadLimited state] == NSOnState];
    }
  else if (sender == _uploadLimit)
    {
      key = @"uploadLimit";
      value = @([_uploadLimit integerValue]);
    }
  else if (sender == _priority)
    {
      key = @"bandwidthPriority";
      value = @([_priority indexOfSelectedItem] - 1);
    }
  else if (sender == _ratioMode)
    {
      key = @"seedRatioMode";
      value = @([_ratioMode indexOfSelectedItem]);
    }
  else if (sender == _ratio)
    {
      key = @"seedRatioLimit";
      value = @([_ratio doubleValue]);
    }
  else if (sender == _idleMode)
    {
      key = @"seedIdleMode";
      value = @([_idleMode indexOfSelectedItem]);
    }
  else if (sender == _idle)
    {
      key = @"seedIdleLimit";
      value = @([_idle integerValue]);
    }
  else
    {
      key = @"peer-limit";
      value = @([_peerLimit integerValue]);
    }
  [_session setTorrentOption: key value: value forTorrents: _ids];
  [self refresh];
}

#pragma mark - Showing

- (void)showTorrents: (NSArray<NSNumber *> *)ids
{
  _ids = [ids copy];
  [self refresh];
}

- (void)refresh
{
  /* Reading while a field is being typed into would take the text away. */
  if (_busy || ![self isWindowLoaded])
    {
      return;
    }
  NSMutableArray<TorrentDetails *> *details = [NSMutableArray array];
  for (NSNumber *torrentID in _ids)
    {
      TorrentDetails *one = [_session detailsOfTorrent: [torrentID integerValue]];
      if (one != nil)
        {
          [details addObject: one];
        }
    }
  _details = details;
  [self showDetails];
}

static void SetState(NSButton *button, BOOL on)
{
  [button setState: on ? NSOnState : NSOffState];
}

- (BOOL)isEditing: (NSTextField *)field
{
  return [field currentEditor] != nil;
}

- (void)setField: (NSTextField *)field string: (NSString *)string
{
  if (![self isEditing: field])
    {
      [field setStringValue: string];
    }
}

- (void)showDetails
{
  TorrentDetails *first = _details.firstObject;
  NSDictionary *values = [TorrentInfoText valuesForDetails: _details
                                                       now: [[NSDate date] timeIntervalSince1970]];
  [_info enumerateKeysAndObjectsUsingBlock: ^(NSString *key, NSTextField *field, BOOL *stop) {
    (void)stop;
    [field setStringValue: values[key] ?: @""];
  }];
  [self setField: _labels string: values[@"labels"]];
  if (![[_comment string] isEqualToString: values[@"comment"]])
    {
      [_comment setString: values[@"comment"]];
    }
  [[self window] setTitle: _details.count == 1
    ? [NSString stringWithFormat: @"%@ - Properties", first.item.name] : @"Torrent Properties"];

  NSMutableArray<TorrentPeer *> *peers = [NSMutableArray array];
  for (TorrentDetails *details in _details)
    {
      [peers addObjectsFromArray: details.peers];
    }
  _peerRows = peers;
  [_peers reloadData];

  BOOL backup = [_showBackup state] == NSOnState;
  NSMutableArray<TorrentTracker *> *trackers = [NSMutableArray array];
  for (TorrentTracker *tracker in first.trackers)
    {
      if (backup || !tracker.backup)
        {
          [trackers addObject: tracker];
        }
    }
  _trackerRows = trackers;
  [_trackers reloadData];
  BOOL single = _details.count == 1;
  [_addTracker setEnabled: single];
  [_editTracker setEnabled: single];
  [_removeTracker setEnabled: single];

  _filesTorrent = single ? _ids.firstObject : nil;
  [_files setFiles: single ? first.files : @[]];

  SetState(_honor, first.honorsSessionLimits);
  SetState(_downloadLimited, first.downloadLimited);
  [self setField: _downloadLimit string: [NSString stringWithFormat: @"%ld", (long)first.downloadLimit]];
  SetState(_uploadLimited, first.uploadLimited);
  [self setField: _uploadLimit string: [NSString stringWithFormat: @"%ld", (long)first.uploadLimit]];
  [_priority selectItemAtIndex: first.bandwidthPriority + 1];
  [_ratioMode selectItemAtIndex: first.ratioMode];
  [self setField: _ratio string: [NSString stringWithFormat: @"%.2f", first.ratioLimit]];
  [_ratio setEnabled: first.ratioMode == TorrentLimitSingle];
  [_idleMode selectItemAtIndex: first.idleMode];
  [self setField: _idle string: [NSString stringWithFormat: @"%ld", (long)first.idleLimit]];
  [_idle setEnabled: first.idleMode == TorrentLimitSingle];
  [self setField: _peerLimit string: [NSString stringWithFormat: @"%ld", (long)first.peerLimit]];
}

#pragma mark - Tables

- (NSInteger)numberOfRowsInTableView: (NSTableView *)tableView
{
  return (NSInteger)(tableView == _peers ? _peerRows.count : _trackerRows.count);
}

- (id)tableView: (NSTableView *)tableView objectValueForTableColumn: (NSTableColumn *)column row: (NSInteger)row
{
  NSString *identifier = [column identifier];

  if (tableView == _peers)
    {
      TorrentPeer *peer = _peerRows[(NSUInteger)row];
      if ([identifier isEqualToString: @"lock"])
        {
          return peer.encrypted ? @"\u2713" : @"";
        }
      if ([identifier isEqualToString: @"up"])
        {
          return peer.uploadRate > 0 ? [TorrentFormat speedString: peer.uploadRate] : @"";
        }
      if ([identifier isEqualToString: @"down"])
        {
          return peer.downloadRate > 0 ? [TorrentFormat speedString: peer.downloadRate] : @"";
        }
      if ([identifier isEqualToString: @"percent"])
        {
          return [NSString stringWithFormat: @"%d", (int)(peer.progress * 100)];
        }
      if ([identifier isEqualToString: @"flags"])
        {
          return peer.flags;
        }
      return [identifier isEqualToString: @"address"] ? peer.address : peer.client;
    }
  TorrentTracker *tracker = _trackerRows[(NSUInteger)row];
  NSString *text = [TorrentInfoText trackerText: tracker showMore: [_showMore state] == NSOnState
                                            now: [[NSDate date] timeIntervalSince1970]];
  return text.length > 0 ? [NSString stringWithFormat: @"%@\n%@", tracker.host, text] : tracker.host;
}

@end
