/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentFilterBar.h"
#import "TorrentFilter.h"
#import "TorrentViews.h"

static NSString *const kShowTitles[] = {
  @"All", @"Active", @"Downloading", @"Seeding", @"Paused", @"Finished", @"Verifying", @"Error"
};

@implementation TorrentFilterBar
{
  TorrentFilter *_filter;
  NSPopUpButton *_activity;
  NSPopUpButton *_tracker;
  NSSearchField *_search;
}

- (instancetype)initWithFrame: (NSRect)frame filter: (TorrentFilter *)filter
{
  self = [super initWithFrame: frame];
  if (self == nil)
    {
      return nil;
    }
  _filter = filter;

  [self addSubview: TorrentLabel(@"Show:", NSMakeRect(8, 6, 46, 20))];

  _activity = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(56, 4, 170, 24) pullsDown: NO];
  [_activity setTarget: self];
  [_activity setAction: @selector(activityChanged:)];
  [self addSubview: _activity];

  _tracker = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(232, 4, 190, 24) pullsDown: NO];
  [_tracker setTarget: self];
  [_tracker setAction: @selector(trackerChanged:)];
  [self addSubview: _tracker];

  _search = [[NSSearchField alloc] initWithFrame: NSMakeRect(430, 5, NSWidth(frame) - 438, 22)];
  [_search setAutoresizingMask: NSViewWidthSizable];
  [[_search cell] setPlaceholderString: @"Search..."];
  [_search setTarget: self];
  [_search setAction: @selector(searchChanged:)];
  [_search setDelegate: (id)self];
  [self addSubview: _search];

  [self updateCounts: @[]];
  return self;
}

- (void)updateCounts: (NSArray<TorrentItem *> *)items
{
  NSArray<NSNumber *> *counts = [TorrentFilter countsPerShowMode: items];

  [_activity removeAllItems];
  for (NSInteger mode = 0; mode < TorrentShowModeCount; mode++)
    {
      NSString *title = [NSString stringWithFormat: @"%@ (%@)", kShowTitles[mode], counts[(NSUInteger)mode]];
      [_activity addItemWithTitle: title];
    }
  [_activity selectItemAtIndex: _filter.showMode];

  NSDictionary<NSString *, NSNumber *> *trackers = [TorrentFilter countsPerTracker: items];
  [_tracker removeAllItems];
  [_tracker addItemWithTitle: [NSString stringWithFormat: @"All Trackers (%lu)", (unsigned long)items.count]];
  for (NSString *name in [trackers.allKeys sortedArrayUsingSelector: @selector(caseInsensitiveCompare:)])
    {
      [_tracker addItemWithTitle: [NSString stringWithFormat: @"%@ (%@)", name, trackers[name]]];
      [[_tracker lastItem] setRepresentedObject: name];
      if ([name isEqualToString: _filter.trackerName])
        {
          [_tracker selectItem: [_tracker lastItem]];
        }
    }
  /* A tracker that no torrent uses any more would filter out everything. */
  if (_filter.trackerName != nil && trackers[_filter.trackerName] == nil)
    {
      _filter.trackerName = nil;
      [_tracker selectItemAtIndex: 0];
    }
}

- (void)activityChanged: (id)sender
{
  _filter.showMode = (TorrentShowMode)[_activity indexOfSelectedItem];
  _changed();
}

- (void)trackerChanged: (id)sender
{
  _filter.trackerName = [[_tracker selectedItem] representedObject];
  _changed();
}

- (void)searchChanged: (id)sender
{
  _filter.text = [_search stringValue];
  _changed();
}

- (void)controlTextDidChange: (NSNotification *)notification
{
  [self searchChanged: _search];
}

- (void)clear
{
  _filter.showMode = TorrentShowAll;
  _filter.trackerName = nil;
  _filter.text = @"";
  [_search setStringValue: @""];
  [_activity selectItemAtIndex: 0];
  [_tracker selectItemAtIndex: 0];
  _changed();
}

@end
