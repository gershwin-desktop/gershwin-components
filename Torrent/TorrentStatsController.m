/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TorrentStatsController.h"
#import "TorrentFormat.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

@implementation TorrentStatsController
{
  id<TorrentSession> _session;
  NSMutableArray<NSTextField *> *_current;
  NSMutableArray<NSTextField *> *_total;
  NSTextField *_started;
  NSTimer *_timer;
}

- (NSBox *)groupTitled: (NSString *)title frame: (NSRect)frame values: (NSMutableArray *)values top: (CGFloat)top
{
  NSBox *box = [[NSBox alloc] initWithFrame: frame];
  [box setTitle: title];
  NSView *content = [box contentView];
  CGFloat y = top;
  for (NSString *name in @[@"Uploaded:", @"Downloaded:", @"Ratio:", @"Duration:"])
    {
      [content addSubview: TorrentLabel(name, NSMakeRect(12, y, 110, 20))];
      NSTextField *value = TorrentLabel(@"", NSMakeRect(126, y, 160, 20));
      [content addSubview: value];
      [values addObject: value];
      y -= 24;
    }
  return box;
}

- (instancetype)initWithSession: (id<TorrentSession>)session
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(200, 200, 340, 340)
              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                backing: NSBackingStoreBuffered
                  defer: NO];
  self = [super initWithWindow: window];
  if (self == nil)
    {
      return nil;
    }
  _session = session;
  _current = [NSMutableArray array];
  _total = [NSMutableArray array];
  [window setTitle: @"Statistics"];
  NSView *content = [window contentView];
  [content addSubview: [self groupTitled: @"Current Session" frame: NSMakeRect(16, 190, 308, 140)
                                  values: _current top: 88]];
  NSBox *total = [self groupTitled: @"Total" frame: NSMakeRect(16, 16, 308, 166) values: _total top: 88];
  _started = TorrentLabel(@"", NSMakeRect(12, 112, 260, 20));
  [[total contentView] addSubview: _started];
  [content addSubview: total];
  [self update];
  _timer = [NSTimer scheduledTimerWithTimeInterval: 1.0 target: self selector: @selector(update)
                                          userInfo: nil repeats: YES];
  return self;
}

static void Show(NSArray<NSTextField *> *fields, TorrentStats *stats)
{
  [fields[0] setStringValue: [TorrentFormat storageString: stats.uploaded]];
  [fields[1] setStringValue: [TorrentFormat storageString: stats.downloaded]];
  [fields[2] setStringValue: [TorrentFormat ratioString: stats.ratio]];
  [fields[3] setStringValue: [TorrentFormat timeString: stats.secondsActive]];
}

- (void)update
{
  if (![[self window] isVisible] && _timer != nil)
    {
      return;
    }
  Show(_current, [_session sessionStats]);
  TorrentStats *total = [_session cumulativeStats];
  Show(_total, total);
  [_started setStringValue: [NSString stringWithFormat: @"Started %llu time%@",
                              total.sessionCount, total.sessionCount == 1 ? @"" : @"s"]];
}

- (IBAction)showWindow: (id)sender
{
  [super showWindow: sender];
  [self update];
}

@end
