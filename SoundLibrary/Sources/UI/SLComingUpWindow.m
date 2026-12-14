/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLComingUpWindow.h"
#import "SLLayout.h"
#import "SLPlaybackController.h"
#import "SLTrack.h"
#import "SLFormat.h"

static const CGFloat kWidth = 420;
static const CGFloat kHeight = 380;
static const CGFloat kMinWidth = 300;
static const CGFloat kMinHeight = 200;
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
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, kHeight)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                  | NSResizableWindowMask | NSUtilityWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Coming Up", nil)];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:YES];
    [_panel setMinSize:NSMakeSize(kMinWidth, kMinHeight)];
    [_panel setFrameAutosaveName:@"SoundLibraryComingUp"];
    NSView *content = [_panel contentView];

    // The playing song heads the list it labels, METRICS_SPACE_8 above it
    // and in from the sides; the list itself reaches the window's edges
    _nowPlaying = SLMakeLabel(@"", METRICS_FONT_SYSTEM_BOLD_13);
    [[_nowPlaying cell] setWraps:NO];
    [[_nowPlaying cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    CGFloat labelHeight = NSHeight([_nowPlaying frame]);
    CGFloat listHeight = kHeight - 2 * METRICS_SPACE_8 - labelHeight;
    [_nowPlaying setFrame:NSMakeRect(METRICS_SPACE_8, listHeight + METRICS_SPACE_8,
                                     kWidth - 2 * METRICS_SPACE_8, labelHeight)];
    [_nowPlaying setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [content addSubview:_nowPlaying];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, listHeight)];
    [_scroll setHasVerticalScroller:YES];
    [_scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    _table = [[NSTableView alloc] initWithFrame:[[_scroll contentView] bounds]];
    NSArray *columns = @[@[@"number", @"", @28], @[@"name", NSLocalizedString(@"Name", nil), @180],
                         @[@"artist", NSLocalizedString(@"Artist", nil), @140], @[@"time", NSLocalizedString(@"Time", nil), @50]];
    for (NSArray *c in columns) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        [[column headerCell] setStringValue:c[1]];
        [column setWidth:[c[2] doubleValue]];
        [column setEditable:NO];
        // As small as the song list's
        [[column dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_11];
        if ([c[0] isEqual:@"time"] || [c[0] isEqual:@"number"]) {
            [[column dataCell] setAlignment:NSRightTextAlignment];
        }
        [_table addTableColumn:column];
    }
    [_table setUsesAlternatingRowBackgroundColors:YES];
    // As tall as the song list's rows, in the same small font
    [_table setRowHeight:METRICS_SMALL_ROW_HEIGHT];
    [_table setDataSource:(id)self];
    [_table setDelegate:(id)self];
    [_table setTarget:self];
    [_table setDoubleAction:@selector(playClicked:)];
    [_scroll setDocumentView:_table];
    [content addSubview:_scroll];

    _emptyNote = SLMakeLabel(NSLocalizedString(@"Nothing is coming up.\nChoose Play Next or Add to Coming Up\nfor songs to play after this one.", nil), nil);
    CGFloat noteHeight = NSHeight([_emptyNote frame]);
    [_emptyNote setFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, floor((listHeight - noteHeight) / 2),
                                    kWidth - 2 * METRICS_CONTENT_SIDE_MARGIN, noteHeight)];
    [_emptyNote setAlignment:NSCenterTextAlignment];
    [_emptyNote setTextColor:[NSColor grayColor]];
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
    [_nowPlaying setStringValue:current ? [NSString stringWithFormat:NSLocalizedString(@"Now playing: %@", nil), current.name ?: @""]
                                        : NSLocalizedString(@"Nothing is playing", nil)];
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
