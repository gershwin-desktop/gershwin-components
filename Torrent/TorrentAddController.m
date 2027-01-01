/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentAddController.h"
#import "TorrentFileTreeView.h"
#import "TorrentFormat.h"
#import "TorrentMetainfo.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

@implementation TorrentAddController
{
  id<TorrentSession> _session;
  TorrentAddRequest *_request;
  NSTextField *_destination;
  NSTextField *_space;
  NSPopUpButton *_priority;
  NSButton *_start;
  NSButton *_trash;
  TorrentFileTreeView *_tree;
}

+ (void)trashSourceOfRequest: (TorrentAddRequest *)request if: (BOOL)trash
{
  if (!trash || request.path == nil)
    {
      return;
    }
  NSInteger tag = 0;
  [[NSWorkspace sharedWorkspace] performFileOperation: NSWorkspaceRecycleOperation
                                               source: [request.path stringByDeletingLastPathComponent]
                                          destination: @""
                                                files: @[[request.path lastPathComponent]]
                                                  tag: &tag];
}

- (instancetype)initWithSession: (id<TorrentSession>)session
                        request: (TorrentAddRequest *)request
                          trash: (BOOL)trash
{
  BOOL hasFiles = request.link == nil;
  CGFloat height = hasFiles ? 420 : 190;
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(200, 160, 560, height)
              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                backing: NSBackingStoreBuffered
                  defer: NO];
  self = [super initWithWindow: window];
  if (self == nil)
    {
      return nil;
    }
  _session = session;
  _request = request;
  [window setTitle: @"Open Torrent"];
  [window setDelegate: (id)self];
  NSView *content = [window contentView];

  TorrentMetainfo *metainfo = nil;
  if (hasFiles)
    {
      NSData *data = request.metainfo ?: [NSData dataWithContentsOfFile: request.path];
      metainfo = data != nil ? [TorrentMetainfo metainfoWithData: data] : nil;
    }

  CGFloat y = height - 34;
  [content addSubview: TorrentLabel(@"Source:", NSMakeRect(16, y, 130, 20))];
  NSString *source = request.link ?: (request.path ?: metainfo.name ?: @"");
  NSTextField *sourceField = TorrentLabel(source, NSMakeRect(150, y, 394, 20));
  [sourceField setSelectable: YES];
  [sourceField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview: sourceField];

  y -= 30;
  [content addSubview: TorrentLabel(@"Destination folder:", NSMakeRect(16, y, 130, 20))];
  _destination = TorrentField(NSMakeRect(150, y, 298, 22));
  [_destination setStringValue: request.downloadDirectory ?: @""];
  [_destination setDelegate: (id)self];
  [_destination setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview: _destination];
  if ([session remoteName] == nil)
    {
      NSButton *choose = TorrentPushButton(@"Choose...", NSMakeRect(456, y - 1, 88, 24), self, @selector(choose:));
      [choose setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
      [content addSubview: choose];
    }
  y -= 22;
  _space = TorrentLabel(@"", NSMakeRect(150, y, 298, 18));
  [_space setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
  [_space setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview: _space];
  [self updateSpace];

  if (hasFiles)
    {
      _tree = [[TorrentFileTreeView alloc] initWithFrame: NSMakeRect(16, 118, 528, y - 126) showProgress: NO];
      [_tree setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [content addSubview: _tree];
      [_tree setFiles: metainfo.files ?: @[]];
    }

  [content addSubview: TorrentLabel(@"Torrent priority:", NSMakeRect(16, 88, 130, 20))];
  _priority = TorrentPopUp(NSMakeRect(150, 86, 140, 24), @[@"Low", @"Normal", @"High"]);
  [_priority selectItemAtIndex: request.priority + 1];
  [content addSubview: _priority];
  _start = TorrentCheckBox(@"Start when added", NSMakeRect(16, 62, 250, 22));
  [_start setState: request.paused ? NSOffState : NSOnState];
  [content addSubview: _start];
  _trash = TorrentCheckBox(@"Move .torrent file to the trash", NSMakeRect(16, 40, 300, 22));
  [_trash setState: trash ? NSOnState : NSOffState];
  [_trash setHidden: request.path == nil];
  [content addSubview: _trash];

  NSButton *open = TorrentPushButton(@"Open", NSMakeRect(448, 10, 96, 24), self, @selector(add:));
  [open setKeyEquivalent: @"\r"];
  NSButton *cancel = TorrentPushButton(@"Cancel", NSMakeRect(344, 10, 96, 24), self, @selector(cancel:));
  [cancel setKeyEquivalent: @"\033"];
  for (NSButton *button in @[open, cancel])
    {
      [button setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
      [content addSubview: button];
    }
  [window setInitialFirstResponder: _destination];
  return self;
}

- (void)updateSpace
{
  long long bytes = [_session freeSpaceInDirectory: [_destination stringValue]];
  [_space setStringValue: bytes < 0 ? @""
    : [NSString stringWithFormat: @"%@ free", [TorrentFormat storageString: (unsigned long long)bytes]]];
}

- (void)controlTextDidEndEditing: (NSNotification *)notification
{
  [self updateSpace];
}

- (void)choose: (id)sender
{
  NSString *folder = TorrentChooseFolder([_destination stringValue]);
  if (folder != nil)
    {
      [_destination setStringValue: folder];
      [self updateSpace];
    }
}

- (void)add: (id)sender
{
  _request.downloadDirectory = [_destination stringValue];
  _request.priority = (TorrentPriority)([_priority indexOfSelectedItem] - 1);
  _request.paused = [_start state] != NSOnState;
  if (_tree != nil)
    {
      NSMutableIndexSet *unwanted = [NSMutableIndexSet indexSet];
      NSMutableIndexSet *high = [NSMutableIndexSet indexSet];
      NSMutableIndexSet *low = [NSMutableIndexSet indexSet];
      [_tree collectUnwanted: unwanted high: high low: low];
      _request.unwantedFiles = unwanted;
      _request.highPriorityFiles = high;
      _request.lowPriorityFiles = low;
    }
  NSError *error = nil;
  if (![_session addTorrent: _request error: &error])
    {
      NSRunAlertPanel(@"Could not add the torrent", @"%@", @"OK", nil, nil, [error localizedDescription] ?: @"");
      return;
    }
  [TorrentAddController trashSourceOfRequest: _request if: [_trash state] == NSOnState];
  [[self window] close];
}

- (void)cancel: (id)sender
{
  [[self window] close];
}

- (void)windowWillClose: (NSNotification *)notification
{
  if (_finished)
    {
      _finished();
    }
}

@end
