/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLComingUpWindow.h"
#import "SLPlaybackController.h"
#import "SLTrack.h"
#import "SLFormat.h"

@implementation SLComingUpWindow
{
    SLPlaybackController *_playback;
    NSPanel *_panel;
    NSTextField *_nowPlaying;
    NSTableView *_table;
    NSScrollView *_scroll;
    NSTextField *_emptyNote;
    NSArray *_tracks;
}

- (instancetype)initWithPlayback:(SLPlaybackController *)playback
{
    self = [super init];
    if (self) {
        _playback = playback;
        _tracks = @[];
    }
    return self;
}

- (void)build
{
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 420, 380)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                  | NSResizableWindowMask | NSUtilityWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:@"Coming Up"];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:YES];
    [_panel setMinSize:NSMakeSize(300, 200)];
    [_panel setFrameAutosaveName:@"SoundLibraryComingUp"];
    NSView *content = [_panel contentView];

    _nowPlaying = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 350, 400, 20)];
    [_nowPlaying setEditable:NO];
    [_nowPlaying setSelectable:NO];
    [_nowPlaying setBordered:NO];
    [_nowPlaying setDrawsBackground:NO];
    [_nowPlaying setFont:[NSFont boldSystemFontOfSize:12]];
    [_nowPlaying setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [[_nowPlaying cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [content addSubview:_nowPlaying];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 420, 344)];
    [_scroll setHasVerticalScroller:YES];
    [_scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    _table = [[NSTableView alloc] initWithFrame:[[_scroll contentView] bounds]];
    NSArray *columns = @[@[@"number", @"", @28], @[@"name", @"Name", @180],
                         @[@"artist", @"Artist", @140], @[@"time", @"Time", @50]];
    for (NSArray *c in columns) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        [[column headerCell] setStringValue:c[1]];
        [column setWidth:[c[2] doubleValue]];
        [column setEditable:NO];
        // As small as the song list's
        [[column dataCell] setFont:[NSFont systemFontOfSize:11]];
        if ([c[0] isEqual:@"time"] || [c[0] isEqual:@"number"]) {
            [[column dataCell] setAlignment:NSRightTextAlignment];
        }
        [_table addTableColumn:column];
    }
    [_table setUsesAlternatingRowBackgroundColors:YES];
    [_table setRowHeight:17];
    [_table setDataSource:(id)self];
    [_table setDelegate:(id)self];
    [_table setTarget:self];
    [_table setDoubleAction:@selector(playClicked:)];
    [_scroll setDocumentView:_table];
    [content addSubview:_scroll];

    _emptyNote = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 150, 380, 60)];
    [_emptyNote setEditable:NO];
    [_emptyNote setSelectable:NO];
    [_emptyNote setBordered:NO];
    [_emptyNote setDrawsBackground:NO];
    [_emptyNote setAlignment:NSCenterTextAlignment];
    [_emptyNote setTextColor:[NSColor grayColor]];
    [_emptyNote setStringValue:@"Nothing is coming up.\nChoose Play Next or Add to Coming Up\nfor songs to play after this one."];
    [_emptyNote setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
    [content addSubview:_emptyNote];
}

- (void)show
{
    if (_panel == nil) {
        [self build];
        [_panel center];
    }
    [self refresh];
    [_panel makeKeyAndOrderFront:nil];
}

- (void)playbackDidChange
{
    if ([_panel isVisible]) {
        [self refresh];
    }
}

- (void)refresh
{
    SLTrack *current = [_playback currentTrack];
    [_nowPlaying setStringValue:current ? [NSString stringWithFormat:@"Now playing: %@", current.name ?: @""]
                                        : @"Nothing is playing"];
    NSArray *tracks = [_playback upcomingTracks];
    // The position ticks twice a second; the list seldom changes
    if (![tracks isEqualToArray:_tracks]) {
        _tracks = tracks;
        [_table reloadData];
    }
    [_emptyNote setHidden:[_tracks count] > 0];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    return (NSInteger)[_tracks count];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (row < 0 || (NSUInteger)row >= [_tracks count]) {
        return nil;
    }
    SLTrack *t = _tracks[(NSUInteger)row];
    NSString *key = [column identifier];
    if ([key isEqual:@"number"]) {
        return [NSString stringWithFormat:@"%ld", (long)row + 1];
    }
    if ([key isEqual:@"name"]) {
        return t.name;
    }
    if ([key isEqual:@"artist"]) {
        return t.artist;
    }
    return t.totalTime > 0 ? SLFormatTime(t.totalTime / 1000.0) : @"";
}

- (void)playClicked:(id)sender
{
    NSInteger row = [_table clickedRow];
    if (row >= 0 && (NSUInteger)row < [_tracks count]) {
        [_playback playUpcomingTrack:_tracks[(NSUInteger)row]];
    }
}

@end
