/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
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

/* A heading with its four counters below it, the labels right-aligned. */
- (void)addSection: (NSString *)title to: (NSView *)view values: (NSMutableArray *)values top: (CGFloat)top
{
  NSTextField *heading = TorrentLabel(title, NSMakeRect(24, top - 17, 280, 17));
  [heading setFont: [NSFont boldSystemFontOfSize: [NSFont systemFontSize]]];
  [view addSubview: heading];
  CGFloat y = top - 42;
  for (NSString *name in @[@"Uploaded:", @"Downloaded:", @"Ratio:", @"Duration:"])
    {
      NSTextField *label = TorrentLabel(name, NSMakeRect(24, y, 112, 17));
      [label setAlignment: NSTextAlignmentRight];
      [view addSubview: label];
      NSTextField *value = TorrentLabel(@"", NSMakeRect(144, y, 152, 17));
      [view addSubview: value];
      [values addObject: value];
      y -= 21;
    }
}

- (instancetype)initWithSession: (id<TorrentSession>)session
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(200, 200, 320, 300)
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
  [self addSection: @"Current Session" to: content values: _current top: 285];
  [self addSection: @"Total" to: content values: _total top: 158];
  _started = TorrentLabel(@"", NSMakeRect(144, 20, 172, 17));
  [content addSubview: _started];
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
