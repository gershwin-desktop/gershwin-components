/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentWindowController.h"
#import <StatusBar/StatusBar.h>
#import "TorrentMainMenu.h"
#import "TorrentAddController.h"
#import "TorrentCell.h"
#import "TorrentFilter.h"
#import "TorrentFilterBar.h"
#import "TorrentFormat.h"
#import "TorrentIcons.h"
#import "TorrentItem.h"
#import "TorrentNewController.h"
#import "TorrentPreferencesController.h"
#import "TorrentPropertiesController.h"
#import "TorrentPrompts.h"
#import "TorrentSession.h"
#import "TorrentStatsController.h"
#import "TorrentStatusBar.h"

/* One refresh per second matches what Transmission shows; faster only
 * repaints the list without showing anything new. */
static const NSTimeInterval kRefreshInterval = 1.0;
static const NSTimeInterval kWatchInterval = 5.0;

static const CGFloat kFilterHeight = 32;
static const CGFloat kStatusHeight = 30;
static const CGFloat kHeaderHeight = 18;

static NSString *const kCompactKey = @"compact-view";
static NSString *const kSortModeKey = @"sort-mode";
static NSString *const kSortReversedKey = @"sort-reversed";
static NSString *const kFilterbarKey = @"show-filterbar";
static NSString *const kStatusbarKey = @"show-statusbar";
static NSString *const kToolbarKey = @"show-toolbar";
static NSString *const kWindowFrameName = @"TorrentMainWindow";

static NSString *const kItemOpen = @"Open";
static NSString *const kItemOpenURL = @"OpenURL";
static NSString *const kItemStart = @"Start";
static NSString *const kItemPause = @"Pause";
static NSString *const kItemRemove = @"Remove";
static NSString *const kItemProperties = @"Properties";

/* Clicking a row that is not selected with the other button selects it, as a
 * context menu acts on what is under the pointer. */
@interface TorrentTableView : NSTableView
@end

@implementation TorrentTableView

- (NSMenu *)menuForEvent: (NSEvent *)event
{
  NSInteger row = [self rowAtPoint: [self convertPoint: [event locationInWindow] fromView: nil]];

  if (row >= 0 && ![self isRowSelected: row])
    {
      [self selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)row] byExtendingSelection: NO];
    }
  return [self menu];
}

- (void)keyDown: (NSEvent *)event
{
  NSString *keys = [event charactersIgnoringModifiers];
  unichar key = keys.length > 0 ? [keys characterAtIndex: 0] : 0;

  if (key != NSDeleteCharacter && key != NSBackspaceCharacter && key != NSDeleteFunctionKey)
    {
      [super keyDown: event];
      return;
    }
  SEL action = ([event modifierFlags] & NSShiftKeyMask)
    ? @selector(deleteSelectedTorrents:) : @selector(removeSelectedTorrents:);
  [NSApp sendAction: action to: [self target] from: self];
}

@end

@interface TorrentWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSToolbarDelegate>
@end

@implementation TorrentWindowController
{
  id<TorrentSession> _session;
  TorrentFilter *_filter;
  NSArray<TorrentItem *> *_all;
  NSArray<TorrentItem *> *_items;
  TorrentTableView *_tableView;
  NSScrollView *_scroll;
  TorrentFilterBar *_filterBar;
  TorrentStatusBar *_statusBar;
  NSTextField *_header;
  NSTimer *_refreshTimer;
  NSTimer *_watchTimer;
  BOOL _refreshing;
  BOOL _loaded;
  NSMutableSet<NSNumber *> *_completed;
  NSMutableSet<NSString *> *_watched;
  NSMutableSet<NSString *> *_clipboardSeen;
  TorrentPreferencesController *_preferences;
  TorrentPropertiesController *_properties;
  TorrentStatsController *_statistics;
  TorrentNewController *_newTorrent;
  NSMutableArray<TorrentAddController *> *_adding;
  NSStatusItem *_statusItem;
}

- (instancetype)initWithSession: (id<TorrentSession>)session
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(100, 100, 780, 480)
              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                       | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                backing: NSBackingStoreBuffered
                  defer: NO];
  self = [super initWithWindow: window];
  if (self == nil)
    {
      return nil;
    }

  [[NSUserDefaults standardUserDefaults] registerDefaults: @{
    kSortModeKey: @(TorrentSortByName),
    kFilterbarKey: @YES,
    kStatusbarKey: @YES,
    kToolbarKey: @YES
  }];
  _session = session;
  _completed = [NSMutableSet set];
  _watched = [NSMutableSet set];
  _clipboardSeen = [NSMutableSet set];
  _adding = [NSMutableArray array];
  _all = @[];
  _items = @[];
  _filter = [[TorrentFilter alloc] init];
  _filter.sortMode = (TorrentSortMode)[[NSUserDefaults standardUserDefaults] integerForKey: kSortModeKey];
  _filter.sortReversed = [[NSUserDefaults standardUserDefaults] boolForKey: kSortReversedKey];

  [window setMinSize: NSMakeSize(600, 300)];
  [window setFrameAutosaveName: kWindowFrameName];
  [self buildContent];
  [self updateTitle];
  [self refresh];

  _refreshTimer = [NSTimer scheduledTimerWithTimeInterval: kRefreshInterval
                                                   target: self
                                                 selector: @selector(refresh)
                                                 userInfo: nil
                                                  repeats: YES];
  _watchTimer = [NSTimer scheduledTimerWithTimeInterval: kWatchInterval
                                                 target: self
                                               selector: @selector(scanWatchFolder)
                                               userInfo: nil
                                                repeats: YES];
  [[NSNotificationCenter defaultCenter] addObserver: self
                                           selector: @selector(readClipboard:)
                                               name: NSApplicationDidBecomeActiveNotification
                                             object: nil];
  return self;
}

- (void)useSession: (id<TorrentSession>)session
{
  _session = session;
  _all = @[];
  _items = @[];
  _loaded = NO;
  [_completed removeAllObjects];
  _preferences = nil;
  _properties = nil;
  _statistics = nil;
  [_statusBar removeFromSuperview];
  _statusBar = [[TorrentStatusBar alloc] initWithFrame: NSMakeRect(0, 0, NSWidth([[[self window] contentView] bounds]), kStatusHeight)
                                               session: _session];
  [_statusBar setAutoresizingMask: NSViewWidthSizable | NSViewMaxYMargin];
  [[[self window] contentView] addSubview: _statusBar];
  [self layoutViews];
  [self updateTitle];
  [_tableView reloadData];
  [self refresh];
}

- (void)updateTitle
{
  NSString *remote = [_session remoteName];
  [[self window] setTitle: remote == nil ? @"Torrent" : [@"Torrent - " stringByAppendingString: remote]];
}

#pragma mark - Building

- (void)buildContent
{
  NSView *content = [[self window] contentView];
  NSRect bounds = [content bounds];
  __weak TorrentWindowController *weakSelf = self;

  _filterBar = [[TorrentFilterBar alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(bounds), kFilterHeight)
                                                filter: _filter];
  [_filterBar setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  _filterBar.changed = ^{
    [weakSelf applyFilter];
  };
  [content addSubview: _filterBar];

  _header = [[NSTextField alloc] initWithFrame: NSMakeRect(8, 0, NSWidth(bounds) - 16, kHeaderHeight)];
  [_header setEditable: NO];
  [_header setBezeled: NO];
  [_header setDrawsBackground: NO];
  [_header setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
  [_header setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview: _header];

  _statusBar = [[TorrentStatusBar alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(bounds), kStatusHeight)
                                               session: _session];
  [_statusBar setAutoresizingMask: NSViewWidthSizable | NSViewMaxYMargin];
  [content addSubview: _statusBar];

  _scroll = [[NSScrollView alloc] initWithFrame: bounds];
  [_scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_scroll setHasVerticalScroller: YES];
  [_scroll setBorderType: NSBezelBorder];

  [[self window] setDelegate: (id)self];

  _tableView = [[TorrentTableView alloc] initWithFrame: [[_scroll contentView] bounds]];
  [_tableView setAllowsMultipleSelection: YES];
  [_tableView setHeaderView: nil];
  [_tableView setCornerView: nil];
  [_tableView setUsesAlternatingRowBackgroundColors: YES];
  [_tableView setIntercellSpacing: NSMakeSize(0, 1)];
  [_tableView setDataSource: self];
  [_tableView setDelegate: self];
  [_tableView setTarget: self];
  [_tableView setDoubleAction: @selector(showProperties:)];

  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: @"torrent"];
  [column setDataCell: [[TorrentCell alloc] init]];
  [column setResizingMask: NSTableColumnAutoresizingMask];
  [column setEditable: NO];
  [column setWidth: NSWidth(bounds) - 20];
  [_tableView addTableColumn: column];
  [_tableView setColumnAutoresizingStyle: NSTableViewUniformColumnAutoresizingStyle];
  [self updateRowHeight];

  [_tableView registerForDraggedTypes: @[NSFilenamesPboardType, NSURLPboardType, NSStringPboardType]];
  [_scroll setDocumentView: _tableView];
  [content addSubview: _scroll];

  NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"TorrentToolbar"];
  [toolbar setDelegate: self];
  [toolbar setAllowsUserCustomization: NO];
  [toolbar setDisplayMode: NSToolbarDisplayModeIconAndLabel];
  [[self window] setToolbar: toolbar];
  [toolbar setVisible: [[NSUserDefaults standardUserDefaults] boolForKey: kToolbarKey]];
  [self layoutViews];
}

- (void)setContextMenu: (NSMenu *)menu
{
  [_tableView setMenu: menu];
}

/* The filter bar, header line and status bar come and go; the list takes what
 * is left. */
- (void)layoutViews
{
  NSRect bounds = [[[self window] contentView] bounds];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  BOOL showFilter = [defaults boolForKey: kFilterbarKey];
  BOOL showStatus = [defaults boolForKey: kStatusbarKey];
  BOOL showHeader = _items.count != _all.count;
  CGFloat top = NSHeight(bounds);

  [_filterBar setHidden: !showFilter];
  if (showFilter)
    {
      top -= kFilterHeight;
      [_filterBar setFrame: NSMakeRect(0, top, NSWidth(bounds), kFilterHeight)];
    }
  [_header setHidden: !showHeader];
  if (showHeader)
    {
      top -= kHeaderHeight;
      [_header setFrame: NSMakeRect(8, top, NSWidth(bounds) - 16, kHeaderHeight)];
    }
  [_statusBar setHidden: !showStatus];
  CGFloat bottom = showStatus ? kStatusHeight : 0;
  [_scroll setFrame: NSMakeRect(0, bottom, NSWidth(bounds), top - bottom)];
  [_tableView sizeLastColumnToFit];
}

- (void)updateRowHeight
{
  BOOL compact = [[NSUserDefaults standardUserDefaults] boolForKey: kCompactKey];
  [_tableView setRowHeight: [TorrentCell rowHeightCompact: compact]];
}

#pragma mark - Toolbar

- (NSArray<NSString *> *)toolbarAllowedItemIdentifiers: (NSToolbar *)toolbar
{
  return [self toolbarDefaultItemIdentifiers: toolbar];
}

- (NSArray<NSString *> *)toolbarDefaultItemIdentifiers: (NSToolbar *)toolbar
{
  return @[kItemOpen, kItemOpenURL, NSToolbarSeparatorItemIdentifier,
           kItemStart, kItemPause, kItemRemove,
           NSToolbarSeparatorItemIdentifier, kItemProperties];
}

- (NSToolbarItem *)toolbar: (NSToolbar *)toolbar
     itemForItemIdentifier: (NSString *)identifier
 willBeInsertedIntoToolbar: (BOOL)flag
{
  NSDictionary *specs = @{
    kItemOpen: @[@"Open", @"toolbar-open", NSStringFromSelector(@selector(openTorrentFile:))],
    kItemOpenURL: @[@"Open URL", @"toolbar-open-url", NSStringFromSelector(@selector(openTorrentURL:))],
    kItemStart: @[@"Start", @"toolbar-start", NSStringFromSelector(@selector(startSelectedTorrents:))],
    kItemPause: @[@"Pause", @"toolbar-pause", NSStringFromSelector(@selector(stopSelectedTorrents:))],
    kItemRemove: @[@"Remove", @"toolbar-remove", NSStringFromSelector(@selector(removeSelectedTorrents:))],
    kItemProperties: @[@"Inspector", @"toolbar-info", NSStringFromSelector(@selector(showProperties:))],
  };
  NSArray *spec = specs[identifier];
  if (spec == nil)
    {
      return nil;
    }
  NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier: identifier];
  [item setLabel: spec[0]];
  [item setPaletteLabel: spec[0]];
  [item setToolTip: spec[0]];
  [item setImage: [TorrentIcons imageNamed: spec[1] size: 20]];
  [item setTarget: self];
  [item setAction: NSSelectorFromString(spec[2])];
  return item;
}

- (BOOL)validateToolbarItem: (NSToolbarItem *)item
{
  return [self actionEnabled: [item action]];
}

#pragma mark - Refreshing

- (void)refresh
{
  if (_refreshing)
    {
      return;
    }
  _refreshing = YES;
  id<TorrentSession> session = _session;
  /* A remote session answers over the network, which must not stall the
   * window. */
  [NSThread detachNewThreadWithBlock: ^{
    NSArray<TorrentItem *> *items = [session snapshot];
    [self performSelectorOnMainThread: @selector(showSnapshot:)
                           withObject: @[session, items]
                        waitUntilDone: NO];
  }];
}

/* Follows the preference, which can change at any time. */
- (void)updateStatusItem
{
  BOOL wanted = [_session boolSettingForKey: @"show-notification-area-icon"];

  if (wanted && _statusItem == nil)
    {
      _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength: NSSquareStatusItemLength];
      [[_statusItem button] setImage: [TorrentIcons imageNamed: @"Torrent" size: 18]];
      [[_statusItem button] setToolTip: @"Torrent"];
      [_statusItem setMenu: [TorrentMainMenu trayMenuWithTarget: self]];
    }
  else if (!wanted && _statusItem != nil)
    {
      [[NSStatusBar systemStatusBar] removeStatusItem: _statusItem];
      _statusItem = nil;
    }
}

- (void)toggleMainWindow: (id)sender
{
  NSWindow *window = [self window];
  if ([window isVisible] && [window isKeyWindow])
    {
      [window orderOut: self];
    }
  else
    {
      [NSApp activateIgnoringOtherApps: YES];
      [window makeKeyAndOrderFront: self];
    }
}

- (void)showSnapshot: (NSArray *)answer
{
  _refreshing = NO;
  if (answer[0] != _session)
    {
      return;
    }
  [self updateStatusItem];
  [self reportChanges: answer[1]];
  _all = answer[1];
  [_filterBar updateCounts: _all];
  [self applyFilter];

  double down = 0;
  double up = 0;
  BOOL sending = NO;
  BOOL receiving = NO;
  for (TorrentItem *item in _all)
    {
      down += item.downloadRate;
      up += item.uploadRate;
      sending = sending || item.peersSendingToUs > 0 || item.webseedsSendingToUs > 0;
      receiving = receiving || item.peersGettingFromUs > 0;
    }
  [_statusBar showDownload: down upload: up sending: sending receiving: receiving];
  [_statusBar refreshTotals];
  [_properties refresh];
}

- (void)applyFilter
{
  NSMutableSet *selectedIDs = [NSMutableSet set];
  for (TorrentItem *item in [self selectedItems])
    {
      [selectedIDs addObject: @(item.torrentID)];
    }
  _items = [_filter filteredAndSorted: _all];
  [_header setStringValue: [NSString stringWithFormat: @"Showing %lu of %lu torrent%@",
                             (unsigned long)_items.count, (unsigned long)_all.count,
                             _all.count == 1 ? @"" : @"s"]];
  [self layoutViews];
  [_tableView reloadData];

  NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
  for (NSUInteger row = 0; row < _items.count; row++)
    {
      if ([selectedIDs containsObject: @(_items[row].torrentID)])
        {
          [indexes addIndex: row];
        }
    }
  [_tableView selectRowIndexes: indexes byExtendingSelection: NO];
}

/* Announces torrents that were added or finished since the last refresh; the
 * first list after start is what was already there. */
- (void)reportChanges: (NSArray<TorrentItem *> *)items
{
  NSMutableSet<NSNumber *> *known = [NSMutableSet set];
  for (TorrentItem *item in _all)
    {
      [known addObject: @(item.torrentID)];
    }
  for (TorrentItem *item in items)
    {
      BOOL done = item.hasMetadata && [item isDone];

      if (_loaded && ![known containsObject: @(item.torrentID)])
        {
          [self notify: @"Torrent Added" text: item.name key: @"torrent-added-notification-enabled"];
        }
      else if (_loaded && done && ![_completed containsObject: @(item.torrentID)]
               && [item isSeeding])
        {
          [self notify: @"Torrent Completed" text: item.name key: @"torrent-complete-notification-enabled"];
          if ([_session boolSettingForKey: @"torrent-complete-sound-enabled"])
            {
              [[NSSound soundNamed: @"Glass"] play];
            }
        }
      if (done)
        {
          [_completed addObject: @(item.torrentID)];
        }
    }
  _loaded = YES;
}

- (void)notify: (NSString *)title text: (NSString *)text key: (NSString *)key
{
  if (![_session boolSettingForKey: key])
    {
      return;
    }
  NSUserNotification *notification = [[NSUserNotification alloc] init];
  [notification setTitle: title];
  [notification setInformativeText: text];
  [[NSUserNotificationCenter defaultUserNotificationCenter] deliverNotification: notification];
}

#pragma mark - Table

- (NSInteger)numberOfRowsInTableView: (NSTableView *)tableView
{
  return (NSInteger)_items.count;
}

- (id)tableView: (NSTableView *)tableView objectValueForTableColumn: (NSTableColumn *)column row: (NSInteger)row
{
  return _items[(NSUInteger)row].name;
}

- (void)tableView: (NSTableView *)tableView willDisplayCell: (id)cell
   forTableColumn: (NSTableColumn *)column row: (NSInteger)row
{
  TorrentCell *torrentCell = cell;
  torrentCell.item = _items[(NSUInteger)row];
  /* The theme paints the selection without marking the cell. */
  [torrentCell setHighlighted: [tableView isRowSelected: row]];
  torrentCell.compact = [[NSUserDefaults standardUserDefaults] boolForKey: kCompactKey];
}

- (NSDragOperation)tableView: (NSTableView *)tableView
                validateDrop: (id<NSDraggingInfo>)info
                 proposedRow: (NSInteger)row
       proposedDropOperation: (NSTableViewDropOperation)operation
{
  [tableView setDropRow: -1 dropOperation: NSTableViewDropOn];
  return [self sourcesOnPasteboard: [info draggingPasteboard]].count > 0 ? NSDragOperationCopy : NSDragOperationNone;
}

- (BOOL)tableView: (NSTableView *)tableView
       acceptDrop: (id<NSDraggingInfo>)info
              row: (NSInteger)row
    dropOperation: (NSTableViewDropOperation)operation
{
  [self addSources: [self sourcesOnPasteboard: [info draggingPasteboard]]];
  return YES;
}

static BOOL IsSource(NSString *text)
{
  NSString *lower = [text lowercaseString];
  return [lower hasPrefix: @"magnet:"] || [lower hasSuffix: @".torrent"];
}

/* Files, addresses and text lines that name a torrent. */
- (NSArray<NSString *> *)sourcesOnPasteboard: (NSPasteboard *)pasteboard
{
  NSMutableArray<NSString *> *sources = [NSMutableArray array];
  NSArray *files = [pasteboard propertyListForType: NSFilenamesPboardType];
  NSString *text = [pasteboard stringForType: NSStringPboardType];

  if ([files isKindOfClass: [NSArray class]])
    {
      for (NSString *file in files)
        {
          if (IsSource(file))
            {
              [sources addObject: file];
            }
        }
    }
  else if (text != nil)
    {
      for (NSString *line in [text componentsSeparatedByString: @"\n"])
        {
          NSString *entry = [line stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          NSURL *url = [NSURL URLWithString: entry];
          if ([url isFileURL])
            {
              entry = [url path];
            }
          if (IsSource(entry))
            {
              [sources addObject: entry];
            }
        }
    }
  return sources;
}

- (void)addSourcesFromPasteboard: (NSPasteboard *)pasteboard
{
  [self addSources: [self sourcesOnPasteboard: pasteboard]];
}

/* Reached through the window's delegate when no text field has the keyboard. */
- (void)paste: (id)sender
{
  [self addSourcesFromPasteboard: [NSPasteboard generalPasteboard]];
}

- (void)readClipboard: (NSNotification *)notification
{
  if (![_session boolSettingForKey: @"read-clipboard"])
    {
      return;
    }
  NSMutableArray<NSString *> *fresh = [NSMutableArray array];
  for (NSString *source in [self sourcesOnPasteboard: [NSPasteboard generalPasteboard]])
    {
      if (![_clipboardSeen containsObject: source])
        {
          [_clipboardSeen addObject: source];
          [fresh addObject: source];
        }
    }
  [self addSources: fresh];
}

- (void)scanWatchFolder
{
  if (![_session boolSettingForKey: @"watch-dir-enabled"])
    {
      return;
    }
  NSString *folder = [_session stringSettingForKey: @"watch-dir"];
  NSMutableArray<NSString *> *found = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder error: NULL])
    {
      NSString *path = [folder stringByAppendingPathComponent: name];
      if ([[name pathExtension] caseInsensitiveCompare: @"torrent"] == NSOrderedSame && ![_watched containsObject: path])
        {
          [_watched addObject: path];
          [found addObject: path];
        }
    }
  [self addSources: found];
}

#pragma mark - Adding

- (void)addSources: (NSArray<NSString *> *)sources
{
  for (NSString *source in sources)
    {
      [self addSource: source showOptions: [_session boolSettingForKey: @"show-options-window"]];
    }
}

- (void)addSource: (NSString *)source showOptions: (BOOL)showOptions
{
  TorrentAddRequest *request = [[TorrentAddRequest alloc] init];

  if ([[source lowercaseString] hasPrefix: @"magnet:"])
    {
      request.link = source;
    }
  else if ([[source lowercaseString] hasPrefix: @"http://"] || [[source lowercaseString] hasPrefix: @"https://"])
    {
      [self downloadSource: source showOptions: showOptions];
      return;
    }
  else
    {
      request.path = source;
    }
  [self addRequest: request showOptions: showOptions];
}

- (void)downloadSource: (NSString *)address showOptions: (BOOL)showOptions
{
  [NSThread detachNewThreadWithBlock: ^{
    NSData *data = [NSData dataWithContentsOfURL: [NSURL URLWithString: address]];
    [self performSelectorOnMainThread: @selector(downloaded:)
                           withObject: @[address, data ?: [NSData data], @(showOptions)]
                        waitUntilDone: NO];
  }];
}

- (void)downloaded: (NSArray *)answer
{
  NSData *data = answer[1];

  if (data.length == 0)
    {
      NSRunAlertPanel(@"Could not add the torrent", @"%@ could not be downloaded.", @"OK", nil, nil, answer[0]);
      return;
    }
  TorrentAddRequest *request = [[TorrentAddRequest alloc] init];
  request.metainfo = data;
  [self addRequest: request showOptions: [answer[2] boolValue]];
}

- (void)addRequest: (TorrentAddRequest *)request showOptions: (BOOL)showOptions
{
  request.downloadDirectory = [_session stringSettingForKey: @"download-dir"];
  request.paused = ![_session boolSettingForKey: @"start-added-torrents"];
  BOOL trash = [_session boolSettingForKey: @"trash-original-torrent-files"];

  if (showOptions)
    {
      TorrentAddController *controller = [[TorrentAddController alloc] initWithSession: _session
                                                                               request: request
                                                                                 trash: trash];
      __weak TorrentWindowController *weakSelf = self;
      __weak TorrentAddController *weakController = controller;
      controller.finished = ^{
        [weakSelf addFinished: weakController];
      };
      [_adding addObject: controller];
      [controller showWindow: self];
      [[controller window] makeKeyAndOrderFront: self];
      return;
    }
  NSError *error = nil;
  if (![_session addTorrent: request error: &error])
    {
      [self showError: error message: @"Could not add the torrent"];
      return;
    }
  [TorrentAddController trashSourceOfRequest: request if: trash];
  [self refresh];
}

- (void)addFinished: (TorrentAddController *)controller
{
  [_adding removeObject: controller];
  [self refresh];
}

- (void)showError: (NSError *)error message: (NSString *)message
{
  NSRunAlertPanel(message, @"%@", @"OK", nil, nil, [error localizedDescription] ?: @"");
}

#pragma mark - Selection

- (NSArray<TorrentItem *> *)selectedItems
{
  NSMutableArray<TorrentItem *> *selected = [NSMutableArray array];
  NSIndexSet *rows = [_tableView selectedRowIndexes];
  for (NSUInteger row = [rows firstIndex]; row != NSNotFound; row = [rows indexGreaterThanIndex: row])
    {
      if (row < _items.count)
        {
          [selected addObject: _items[row]];
        }
    }
  return selected;
}

- (NSArray<NSNumber *> *)selectedIDs
{
  NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
  for (TorrentItem *item in [self selectedItems])
    {
      [ids addObject: @(item.torrentID)];
    }
  return ids;
}

- (NSArray<NSNumber *> *)allIDs
{
  NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
  for (TorrentItem *item in _all)
    {
      [ids addObject: @(item.torrentID)];
    }
  return ids;
}

- (void)tableViewSelectionDidChange: (NSNotification *)notification
{
  [[[self window] toolbar] validateVisibleItems];
  if ([[_properties window] isVisible])
    {
      [_properties showTorrents: [self selectedIDs]];
    }
}

#pragma mark - File menu

- (void)openTorrentFile: (id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: @"Open Torrent"];
  [panel setAllowedFileTypes: @[@"torrent"]];
  [panel setAllowsMultipleSelection: YES];
  NSButton *options = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 240, 22)];
  [options setButtonType: NSSwitchButton];
  [options setTitle: @"Show options dialog"];
  [options setState: [_session boolSettingForKey: @"show-options-window"] ? NSOnState : NSOffState];
  [panel setAccessoryView: options];
  if ([panel runModal] != NSModalResponseOK)
    {
      return;
    }
  for (NSURL *url in [panel URLs])
    {
      [self addSource: [url path] showOptions: [options state] == NSOnState];
    }
}

- (void)openTorrentURL: (id)sender
{
  NSArray<NSString *> *onClipboard = [self sourcesOnPasteboard: [NSPasteboard generalPasteboard]];
  NSString *address = [TorrentPrompts askForURLWithDefault: onClipboard.firstObject ?: @""];

  if (address.length > 0)
    {
      [self addSource: address showOptions: [_session boolSettingForKey: @"show-options-window"]];
    }
}

- (void)newTorrent: (id)sender
{
  _newTorrent = [[TorrentNewController alloc] initWithSession: _session];
  [_newTorrent showWindow: self];
}

- (void)startAllTorrents: (id)sender
{
  [_session startTorrents: [self allIDs]];
  [self refresh];
}

- (void)pauseAllTorrents: (id)sender
{
  [_session stopTorrents: [self allIDs]];
  [self refresh];
}

#pragma mark - Edit menu

- (void)selectAllTorrents: (id)sender
{
  /* The menu takes Command-A before a text field being edited sees it. */
  id responder = [[NSApp keyWindow] firstResponder];
  if ([responder isKindOfClass: [NSText class]])
    {
      [responder selectAll: sender];
      return;
    }
  [_tableView selectAll: sender];
}

- (void)deselectAllTorrents: (id)sender
{
  [_tableView deselectAll: sender];
}

- (void)changeSession: (id)sender
{
  [NSApp sendAction: @selector(changeSessionFrom:) to: [NSApp delegate] from: self];
}

- (void)showPreferences: (id)sender
{
  if (_preferences == nil)
    {
      _preferences = [[TorrentPreferencesController alloc] initWithSession: _session];
    }
  [_preferences showWindow: self];
}

#pragma mark - Torrent menu

- (void)showProperties: (id)sender
{
  NSArray<NSNumber *> *ids = [self selectedIDs];
  if (ids.count == 0)
    {
      return;
    }
  if (_properties == nil)
    {
      _properties = [[TorrentPropertiesController alloc] initWithSession: _session];
    }
  [_properties showTorrents: ids];
  [_properties showWindow: self];
}

- (void)openTorrentFolder: (id)sender
{
  TorrentItem *item = [self selectedItems].firstObject;
  if (item == nil)
    {
      return;
    }
  /* A torrent with several files keeps them in a folder of its name. */
  NSString *folder = [item.downloadDirectory stringByAppendingPathComponent: item.name];
  BOOL isDirectory = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath: folder isDirectory: &isDirectory] || !isDirectory)
    {
      folder = item.downloadDirectory;
    }
  [[NSWorkspace sharedWorkspace] openFile: folder];
}

- (void)startSelectedTorrents: (id)sender
{
  [_session startTorrents: [self selectedIDs]];
  [self refresh];
}

- (void)startSelectedTorrentsNow: (id)sender
{
  [_session startTorrentsNow: [self selectedIDs]];
  [self refresh];
}

- (void)stopSelectedTorrents: (id)sender
{
  [_session stopTorrents: [self selectedIDs]];
  [self refresh];
}

- (void)askTrackerForMorePeers: (id)sender
{
  [_session reannounceTorrents: [self selectedIDs]];
}

- (void)queueMoveTop: (id)sender
{
  [_session moveTorrents: [self selectedIDs] inQueue: TorrentQueueMoveTop];
  [self refresh];
}

- (void)queueMoveUp: (id)sender
{
  [_session moveTorrents: [self selectedIDs] inQueue: TorrentQueueMoveUp];
  [self refresh];
}

- (void)queueMoveDown: (id)sender
{
  [_session moveTorrents: [self selectedIDs] inQueue: TorrentQueueMoveDown];
  [self refresh];
}

- (void)queueMoveBottom: (id)sender
{
  [_session moveTorrents: [self selectedIDs] inQueue: TorrentQueueMoveBottom];
  [self refresh];
}

- (void)setLocation: (id)sender
{
  TorrentItem *first = [self selectedItems].firstObject;
  BOOL move = YES;
  NSString *directory = [TorrentPrompts askForLocationWithDefault: first.downloadDirectory
                                                          session: _session
                                                         moveData: &move];
  if (directory.length > 0)
    {
      [_session setLocation: directory ofTorrents: [self selectedIDs] moveData: move];
      [self refresh];
    }
}

- (void)verifySelectedTorrents: (id)sender
{
  [_session verifyTorrents: [self selectedIDs]];
  [self refresh];
}

- (void)copyMagnetLink: (id)sender
{
  TorrentItem *item = [self selectedItems].firstObject;
  NSString *link = [_session detailsOfTorrent: item.torrentID].magnetLink;
  if (link.length == 0)
    {
      return;
    }
  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
  [pasteboard declareTypes: @[NSStringPboardType] owner: nil];
  [pasteboard setString: link forType: NSStringPboardType];
}

- (void)removeSelectedTorrents: (id)sender
{
  [self removeDeletingData: NO];
}

- (void)deleteSelectedTorrents: (id)sender
{
  [self removeDeletingData: YES];
}

- (void)removeDeletingData: (BOOL)deleteData
{
  NSArray<TorrentItem *> *selected = [self selectedItems];
  /* Menu actions stay reachable while a dialog is up. */
  if (selected.count == 0 || [NSApp modalWindow] != nil)
    {
      return;
    }
  if (![TorrentPrompts confirmRemovalOf: selected deletingData: deleteData])
    {
      return;
    }
  [_session removeTorrents: [self selectedIDs] deleteData: deleteData];
  [_tableView deselectAll: self];
  [self refresh];
}

#pragma mark - View menu

- (void)toggleCompactView: (id)sender
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setBool: ![defaults boolForKey: kCompactKey] forKey: kCompactKey];
  [self updateRowHeight];
  [_tableView reloadData];
}

- (void)toggle: (NSString *)key
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setBool: ![defaults boolForKey: key] forKey: key];
  [self layoutViews];
}

- (void)toggleToolbar: (id)sender
{
  [self toggle: kToolbarKey];
  [[[self window] toolbar] setVisible: [[NSUserDefaults standardUserDefaults] boolForKey: kToolbarKey]];
  [self layoutViews];
}

- (void)toggleFilterBar: (id)sender
{
  [self toggle: kFilterbarKey];
}

- (void)toggleStatusBar: (id)sender
{
  [self toggle: kStatusbarKey];
}

- (void)sortBy: (TorrentSortMode)mode
{
  _filter.sortMode = mode;
  [[NSUserDefaults standardUserDefaults] setInteger: mode forKey: kSortModeKey];
  [self applyFilter];
}

- (void)sortByActivity: (id)sender
{
  [self sortBy: TorrentSortByActivity];
}

- (void)sortByAge: (id)sender
{
  [self sortBy: TorrentSortByAge];
}

- (void)sortByName: (id)sender
{
  [self sortBy: TorrentSortByName];
}

- (void)sortByProgress: (id)sender
{
  [self sortBy: TorrentSortByProgress];
}

- (void)sortByQueue: (id)sender
{
  [self sortBy: TorrentSortByQueue];
}

- (void)sortByRatio: (id)sender
{
  [self sortBy: TorrentSortByRatio];
}

- (void)sortBySize: (id)sender
{
  [self sortBy: TorrentSortBySize];
}

- (void)sortByState: (id)sender
{
  [self sortBy: TorrentSortByState];
}

- (void)sortByETA: (id)sender
{
  [self sortBy: TorrentSortByETA];
}

- (void)reverseSortOrder: (id)sender
{
  _filter.sortReversed = !_filter.sortReversed;
  [[NSUserDefaults standardUserDefaults] setBool: _filter.sortReversed forKey: kSortReversedKey];
  [self applyFilter];
}

#pragma mark - Help menu

- (void)showStatistics: (id)sender
{
  if (_statistics == nil)
    {
      _statistics = [[TorrentStatsController alloc] initWithSession: _session];
    }
  [_statistics showWindow: self];
}

- (void)donate: (id)sender
{
  [[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: @"https://transmissionbt.com/donate/"]];
}

- (void)showHelp: (id)sender
{
  [[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: @"https://transmissionbt.com/help/"]];
}

#pragma mark - Validation

/* Which actions the selection allows, as in Transmission-Qt. */
- (BOOL)actionEnabled: (SEL)action
{
  NSArray<TorrentItem *> *selected = [self selectedItems];
  NSUInteger paused = 0;
  NSUInteger queued = 0;
  NSUInteger withMetadata = 0;
  NSUInteger canAnnounce = 0;

  for (TorrentItem *item in selected)
    {
      paused += [item isPaused] ? 1 : 0;
      queued += [item isQueued] ? 1 : 0;
      withMetadata += item.hasMetadata ? 1 : 0;
      canAnnounce += item.canAnnounceNow ? 1 : 0;
    }
  NSUInteger count = selected.count;

  if (action == @selector(verifySelectedTorrents:))
    {
      return withMetadata > 0;
    }
  if (action == @selector(removeSelectedTorrents:) || action == @selector(deleteSelectedTorrents:)
      || action == @selector(showProperties:) || action == @selector(deselectAllTorrents:)
      || action == @selector(setLocation:) || action == @selector(queueMoveTop:)
      || action == @selector(queueMoveUp:) || action == @selector(queueMoveDown:)
      || action == @selector(queueMoveBottom:))
    {
      return count > 0;
    }
  if (action == @selector(openTorrentFolder:))
    {
      return count == 1 && withMetadata == 1 && [_session remoteName] == nil;
    }
  if (action == @selector(copyMagnetLink:))
    {
      return count == 1;
    }
  if (action == @selector(selectAllTorrents:))
    {
      return count < _items.count;
    }
  if (action == @selector(startAllTorrents:) || action == @selector(pauseAllTorrents:))
    {
      BOOL start = action == @selector(startAllTorrents:);
      for (TorrentItem *item in _all)
        {
          if ([item isPaused] == start)
            {
              return YES;
            }
        }
      return NO;
    }
  if (action == @selector(startSelectedTorrents:))
    {
      return paused > 0;
    }
  if (action == @selector(startSelectedTorrentsNow:))
    {
      return paused + queued > 0;
    }
  if (action == @selector(stopSelectedTorrents:))
    {
      return paused < count;
    }
  if (action == @selector(askTrackerForMorePeers:))
    {
      return count > 0 && canAnnounce == count;
    }
  return YES;
}

- (BOOL)validateMenuItem: (NSMenuItem *)item
{
  SEL action = [item action];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary *toggles = @{
    NSStringFromSelector(@selector(toggleCompactView:)): kCompactKey,
    NSStringFromSelector(@selector(toggleToolbar:)): kToolbarKey,
    NSStringFromSelector(@selector(toggleFilterBar:)): kFilterbarKey,
    NSStringFromSelector(@selector(toggleStatusBar:)): kStatusbarKey,
    NSStringFromSelector(@selector(reverseSortOrder:)): kSortReversedKey,
  };
  NSString *key = toggles[NSStringFromSelector(action)];
  if (key != nil)
    {
      [item setState: [defaults boolForKey: key] ? NSOnState : NSOffState];
      return YES;
    }

  SEL sorts[] = { @selector(sortByActivity:), @selector(sortByAge:), @selector(sortByETA:),
                  @selector(sortByName:), @selector(sortByProgress:), @selector(sortByQueue:),
                  @selector(sortByRatio:), @selector(sortBySize:), @selector(sortByState:) };
  for (NSInteger mode = 0; mode < 9; mode++)
    {
      if (action == sorts[mode])
        {
          [item setState: _filter.sortMode == mode ? NSOnState : NSOffState];
          return YES;
        }
    }
  return [self actionEnabled: action];
}

@end
