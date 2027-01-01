/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentNewController.h"
#import "TorrentFormat.h"
#import "TorrentMaker.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

/* 16 kB to 16 MB, as Transmission offers them. */
static const int kSmallestPieceExponent = 14;
static const int kLargestPieceExponent = 24;

@implementation TorrentNewController
{
  id<TorrentSession> _session;
  TorrentMaker *_maker;
  NSTextField *_saveTo;
  NSButton *_folderRadio;
  NSButton *_fileRadio;
  NSTextField *_sourcePath;
  NSTextField *_sizeText;
  NSSlider *_pieceSlider;
  NSTextView *_trackers;
  NSButton *_commentCheck;
  NSTextField *_comment;
  NSButton *_sourceCheck;
  NSTextField *_source;
  NSButton *_private;
  NSButton *_create;
  NSProgressIndicator *_bar;
  NSTextField *_status;
  NSTimer *_timer;
  NSString *_written;
}

- (instancetype)initWithSession: (id<TorrentSession>)session
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(180, 100, 540, 520)
              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                backing: NSBackingStoreBuffered
                  defer: NO];
  self = [super initWithWindow: window];
  if (self == nil)
    {
      return nil;
    }
  _session = session;
  [window setTitle: @"New Torrent"];
  [window setDelegate: (id)self];
  NSView *content = [window contentView];
  NSString *home = NSHomeDirectory();

  NSTextField *files = TorrentLabel(@"Files", NSMakeRect(16, 486, 200, 20));
  [files setFont: [NSFont boldSystemFontOfSize: [NSFont systemFontSize]]];
  [content addSubview: files];
  [content addSubview: TorrentLabel(@"Save to:", NSMakeRect(28, 458, 100, 20))];
  _saveTo = TorrentField(NSMakeRect(130, 458, 282, 22));
  [_saveTo setStringValue: home];
  [content addSubview: _saveTo];
  [content addSubview: TorrentPushButton(@"Choose...", NSMakeRect(424, 459, 100, 20), self, @selector(chooseSaveTo:))];

  _folderRadio = TorrentRadioButton(@"Source folder:", NSMakeRect(28, 430, 130, 22));
  _fileRadio = TorrentRadioButton(@"Source file:", NSMakeRect(28, 402, 130, 22));
  [_folderRadio setState: NSOnState];
  for (NSButton *radio in @[_folderRadio, _fileRadio])
    {
      [radio setTarget: self];
      [radio setAction: @selector(pickSourceKind:)];
      [content addSubview: radio];
    }
  _sourcePath = TorrentLabel(@"", NSMakeRect(164, 416, 264, 22));
  [content addSubview: _sourcePath];
  [content addSubview: TorrentPushButton(@"Choose...", NSMakeRect(424, 417, 100, 20), self, @selector(chooseSource:))];

  _sizeText = TorrentLabel(@"No source selected", NSMakeRect(28, 376, 496, 18));
  [content addSubview: _sizeText];
  [content addSubview: TorrentLabel(@"Piece size:", NSMakeRect(28, 350, 100, 20))];
  _pieceSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(130, 350, 394, 20)];
  [_pieceSlider setMinValue: kSmallestPieceExponent];
  [_pieceSlider setMaxValue: kLargestPieceExponent];
  [_pieceSlider setNumberOfTickMarks: kLargestPieceExponent - kSmallestPieceExponent + 1];
  [_pieceSlider setAllowsTickMarkValuesOnly: YES];
  [_pieceSlider setTarget: self];
  [_pieceSlider setAction: @selector(pieceSizeChanged:)];
  [content addSubview: _pieceSlider];

  NSTextField *properties = TorrentLabel(@"Properties", NSMakeRect(16, 318, 200, 20));
  [properties setFont: [NSFont boldSystemFontOfSize: [NSFont systemFontSize]]];
  [content addSubview: properties];
  [content addSubview: TorrentLabel(@"Trackers:", NSMakeRect(28, 290, 100, 20))];
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(130, 216, 394, 96)];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  _trackers = [[NSTextView alloc] initWithFrame: [[scroll contentView] bounds]];
  [_trackers setAutoresizingMask: NSViewWidthSizable];
  [scroll setDocumentView: _trackers];
  [content addSubview: scroll];
  NSTextField *help = TorrentLabel(
    @"To add a backup URL add it on the next line after the primary URL.\nTo add another primary URL, add it after a blank line.",
    NSMakeRect(130, 180, 394, 32));
  [help setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
  [content addSubview: help];

  _commentCheck = TorrentCheckBox(@"Comment:", NSMakeRect(28, 150, 100, 22));
  _comment = TorrentField(NSMakeRect(130, 150, 394, 22));
  _sourceCheck = TorrentCheckBox(@"Source:", NSMakeRect(28, 122, 100, 22));
  _source = TorrentField(NSMakeRect(130, 122, 394, 22));
  _private = TorrentCheckBox(@"Private torrent", NSMakeRect(28, 94, 200, 22));
  for (NSView *view in @[_commentCheck, _comment, _sourceCheck, _source, _private])
    {
      [content addSubview: view];
    }

  _bar = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(16, 60, 508, 14)];
  [_bar setIndeterminate: NO];
  [_bar setMaxValue: 1.0];
  [_bar setHidden: YES];
  [content addSubview: _bar];
  _status = TorrentLabel(@"", NSMakeRect(16, 40, 508, 18));
  [content addSubview: _status];

  _create = TorrentPushButton(@"Create", NSMakeRect(416, 20, 100, 20), self, @selector(create:));
  [_create setEnabled: NO];
  [content addSubview: _create];
  [content addSubview: TorrentPushButton(@"Cancel", NSMakeRect(304, 20, 100, 20), window, @selector(performClose:))];
  return self;
}

- (void)chooseSaveTo: (id)sender
{
  NSString *folder = TorrentChooseFolder([_saveTo stringValue]);
  if (folder != nil)
    {
      [_saveTo setStringValue: folder];
    }
}

- (void)pickSourceKind: (id)sender
{
  [_folderRadio setState: sender == _folderRadio ? NSOnState : NSOffState];
  [_fileRadio setState: sender == _fileRadio ? NSOnState : NSOffState];
}

- (void)chooseSource: (id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  BOOL folder = [_folderRadio state] == NSOnState;
  [panel setCanChooseFiles: !folder];
  [panel setCanChooseDirectories: folder];
  [panel setAllowsMultipleSelection: NO];
  if ([panel runModal] != NSModalResponseOK)
    {
      return;
    }
  NSString *path = [[[panel URLs] firstObject] path];
  [_sourcePath setStringValue: path];
  _maker = [[TorrentMaker alloc] initWithSource: path];
  [self showSize];
}

- (void)showSize
{
  BOOL empty = _maker.fileCount == 0 || _maker.totalSize == 0;
  [_create setEnabled: !empty];
  [_pieceSlider setEnabled: !empty];
  if (empty)
    {
      [_sizeText setStringValue: @"No source selected"];
      return;
    }
  [_pieceSlider setDoubleValue: round(log2((double)_maker.pieceSize))];
  [_sizeText setStringValue: [NSString stringWithFormat: @"%@ in %lu file%@; %llu piece%@ @ %@",
    [TorrentFormat storageString: _maker.totalSize],
    (unsigned long)_maker.fileCount, _maker.fileCount == 1 ? @"" : @"s",
    _maker.pieceCount, _maker.pieceCount == 1 ? @"" : @"s",
    [TorrentFormat storageString: _maker.pieceSize]]];
}

- (void)pieceSizeChanged: (id)sender
{
  _maker.pieceSize = 1ULL << (int)round([_pieceSlider doubleValue]);
  [self showSize];
}

- (void)create: (id)sender
{
  NSString *name = [[[_sourcePath stringValue] lastPathComponent] stringByAppendingPathExtension: @"torrent"];
  _written = [[_saveTo stringValue] stringByAppendingPathComponent: name];
  _maker.trackers = [_trackers string];
  _maker.comment = [_commentCheck state] == NSOnState ? [_comment stringValue] : @"";
  _maker.source = [_sourceCheck state] == NSOnState ? [_source stringValue] : @"";
  _maker.isPrivate = [_private state] == NSOnState;

  [_create setEnabled: NO];
  [_bar setHidden: NO];
  [_status setStringValue: [NSString stringWithFormat: @"Creating \"%@\"...", name]];
  _timer = [NSTimer scheduledTimerWithTimeInterval: 0.2 target: self selector: @selector(showProgress)
                                          userInfo: nil repeats: YES];
  [_maker writeToFile: _written completion: ^(NSString *errorText) {
    [self finishedWithError: errorText];
  }];
}

- (void)showProgress
{
  [_bar setDoubleValue: [_maker progress]];
}

- (void)finishedWithError: (NSString *)errorText
{
  [_timer invalidate];
  _timer = nil;
  [_bar setHidden: YES];
  [_create setEnabled: YES];
  if (errorText != nil)
    {
      [_status setStringValue: errorText];
      return;
    }
  [_status setStringValue: [@"Created " stringByAppendingString: _written]];
}

- (void)windowWillClose: (NSNotification *)notification
{
  [_maker cancel];
  [_timer invalidate];
  _timer = nil;
}

@end
