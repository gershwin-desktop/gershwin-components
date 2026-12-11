/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLCovers.h"
#import "SLUndo.h"
#import "SLLibrary.h"
#import "SLLibraryStore.h"
#import "SLPlaylist.h"
#import "SLTrack.h"
#import "SLFormat.h"
#import "SLPlaybackController.h"
#import "SLImporter.h"
#import "SLGlyphs.h"
#include <math.h>

static NSString *const kPlayingColumn = @"playing";
static NSString *const kAlbumColumn = @"albumArtwork";
// The Album view's cover column, and the margin round each cover
static const CGFloat kAlbumColumnWidth = 132;
static const CGFloat kAlbumCoverMargin = 7;
static const CGFloat kAlbumCaptionHeight = 30;
static NSString *const kColumnsDefault = @"SoundLibraryColumns";
static NSString *const kWidthsDefault = @"SoundLibraryColumnWidths";

/// One column the song list can show.
typedef struct {
    __unsafe_unretained NSString *identifier;
    const char *title;
    CGFloat width;
    BOOL right;
} SLColumnSpec;

static SLColumnSpec columnSpecs(NSUInteger i, NSUInteger *count)
{
    SLColumnSpec specs[] = {
        {SLColumnPlaylistOrder, "#", 34, YES},
        {SLColumnName, "Name", 220, NO},
        {SLColumnTime, "Time", 52, YES},
        {SLColumnArtist, "Artist", 150, NO},
        {SLColumnAlbum, "Album", 150, NO},
        {SLColumnGenre, "Genre", 90, NO},
        {SLColumnRating, "Rating", 72, NO},
        {SLColumnPlayCount, "Plays", 46, YES},
        {SLColumnAlbumArtist, "Album Artist", 130, NO},
        {SLColumnComposer, "Composer", 120, NO},
        {SLColumnYear, "Year", 44, YES},
        {SLColumnTrackNumber, "Track #", 60, YES},
        {SLColumnDiscNumber, "Disc #", 52, YES},
        {SLColumnLastPlayed, "Last Played", 120, NO},
        {SLColumnDateAdded, "Date Added", 120, NO},
        {SLColumnBitRate, "Bit Rate", 70, YES},
        {SLColumnSampleRate, "Sample Rate", 80, YES},
        {SLColumnSize, "Size", 64, YES},
        {SLColumnKind, "Kind", 120, NO},
        {SLColumnComments, "Comments", 150, NO},
        {SLColumnGrouping, "Grouping", 120, NO},
        {SLColumnBPM, "BPM", 44, YES},
        {SLColumnSkipCount, "Skips", 46, YES},
        {SLColumnLastSkipped, "Last Skipped", 120, NO},
    };
    if (count) {
        *count = sizeof(specs) / sizeof(specs[0]);
    }
    return specs[MIN(i, sizeof(specs) / sizeof(specs[0]) - 1)];
}

static NSArray *defaultColumns(void)
{
    return @[SLColumnPlaylistOrder, SLColumnName, SLColumnTime, SLColumnArtist, SLColumnAlbum,
             SLColumnGenre, SLColumnRating, SLColumnPlayCount];
}

@implementation SLMainWindowController (Songs)

#pragma mark - Building

- (NSTableView *)browserTableTitled:(NSString *)title
{
    NSTableView *t = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:title];
    [[c headerCell] setStringValue:title];
    [c setEditable:NO];
    [c setWidth:200];
    [c setResizingMask:NSTableColumnAutoresizingMask];
    [t addTableColumn:c];
    [t setColumnAutoresizingStyle:NSTableViewUniformColumnAutoresizingStyle];
    [t setAllowsMultipleSelection:YES];
    [t setAllowsEmptySelection:NO];
    [t setUsesAlternatingRowBackgroundColors:YES];
    [t setRowHeight:17];
    [t setDataSource:self];
    [t setDelegate:self];
    return t;
}

- (void)buildSongViews
{
    NSView *pane = self.contentPane;

    self.browserPane = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 150)];
    NSMutableArray *tables = [NSMutableArray array];
    // In SLBrowserColumn order; Composer is shown only when asked for
    for (NSString *title in @[@"Genre", @"Artist", @"Album", @"Composer"]) {
        NSTableView *t = [self browserTableTitled:title];
        NSScrollView *scroll = [self scrollViewWithTable:t];
        [scroll setHasHorizontalScroller:NO];
        [scroll setBorderType:NSBezelBorder];
        [self.browserPane addSubview:scroll];
        [tables addObject:t];
    }
    self.browserTables = tables;
    self.browserValues = @[@[], @[], @[], @[]];
    [pane addSubview:self.browserPane];

    self.flowView = [[ItemFlowView alloc] initWithFrame:NSMakeRect(-2, -2, 1, 1)];
    [self.flowView setDataSource:self];
    [self.flowView setDelegate:self];
    [pane addSubview:self.flowView];
    // The album in the middle, named below the covers
    NSTextField *caption = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 400, 36)];
    [caption setEditable:NO];
    [caption setSelectable:NO];
    [caption setBordered:NO];
    [caption setDrawsBackground:YES];
    [caption setBackgroundColor:[NSColor blackColor]];
    [caption setTextColor:[NSColor whiteColor]];
    [caption setAlignment:NSCenterTextAlignment];
    [caption setFont:[NSFont boldSystemFontOfSize:12]];
    [[caption cell] setWraps:YES];
    [caption setHidden:YES];
    self.flowCaption = caption;
    [pane addSubview:caption];

    SLSongTableView *table = [[SLSongTableView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
    [table setActions:self];
    [table setRatingColumnIdentifier:SLColumnRating];
    [table setAllowsMultipleSelection:YES];
    [table setAllowsColumnReordering:YES];
    [table setAllowsColumnResizing:YES];
    [table setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
    [table setRowHeight:17];
    [table setIntercellSpacing:NSMakeSize(4, 1)];
    [table setDataSource:self];
    [table setDelegate:self];
    [table setTarget:self];
    [table setDoubleAction:@selector(songDoubleClicked:)];
    [table registerForDraggedTypes:@[SLTrackIDsPboardType, NSFilenamesPboardType]];
    [table setDraggingSourceOperationMask:NSDragOperationCopy | NSDragOperationMove forLocal:YES];
    [table setDraggingSourceOperationMask:NSDragOperationCopy forLocal:NO];
    self.songTable = table;
    [self loadColumnSettings];
    [table setMenu:[self songContextMenu]];
    self.songScroll = [self scrollViewWithTable:table];
    [pane addSubview:self.songScroll];

    self.gridView = [[SLAlbumGridView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
    [self.gridView setDelegate:self];
    self.gridScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
    [self.gridScroll setHasVerticalScroller:YES];
    [self.gridScroll setBorderType:NSNoBorder];
    [self.gridScroll setDocumentView:self.gridView];
    [pane addSubview:self.gridScroll];
}

#pragma mark - Columns

- (NSTableColumn *)makeColumn:(SLColumnSpec)spec
{
    NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:spec.identifier];
    [[c headerCell] setStringValue:[NSString stringWithUTF8String:spec.title]];
    [c setWidth:spec.width];
    [c setMinWidth:24];
    [c setEditable:NO];
    [c setResizingMask:NSTableColumnUserResizingMask];
    if ([spec.identifier isEqual:SLColumnRating]) {
        [c setDataCell:[[SLRatingCell alloc] initTextCell:@""]];
    }
    NSCell *cell = [c dataCell];
    [cell setFont:[NSFont systemFontOfSize:11]];
    if (spec.right) {
        [cell setAlignment:NSRightTextAlignment];
    }
    if ([cell respondsToSelector:@selector(setLineBreakMode:)]) {
        [(NSTextFieldCell *)cell setLineBreakMode:NSLineBreakByTruncatingTail];
    }
    return c;
}

- (NSArray *)visibleColumnIdentifiers
{
    NSMutableArray *ids = [NSMutableArray array];
    for (NSTableColumn *c in [self.songTable tableColumns]) {
        if (![[c identifier] isEqual:kPlayingColumn] && ![[c identifier] isEqual:kAlbumColumn]) {
            [ids addObject:[c identifier]];
        }
    }
    return ids;
}

- (void)loadColumnSettings
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSArray *wanted = [defaults arrayForKey:kColumnsDefault] ?: defaultColumns();
    NSDictionary *widths = [defaults dictionaryForKey:kWidthsDefault];
    for (NSTableColumn *c in [[self.songTable tableColumns] copy]) {
        [self.songTable removeTableColumn:c];
    }
    // The playing song's speaker, always first
    NSTableColumn *playing = [[NSTableColumn alloc] initWithIdentifier:kPlayingColumn];
    [[playing headerCell] setStringValue:@""];
    [playing setWidth:18];
    [playing setMinWidth:18];
    [playing setMaxWidth:18];
    [playing setEditable:NO];
    [playing setResizingMask:NSTableColumnNoResizing];
    [playing setDataCell:[[NSImageCell alloc] initImageCell:nil]];
    [self.songTable addTableColumn:playing];

    NSUInteger count = 0;
    columnSpecs(0, &count);
    for (NSString *identifier in wanted) {
        NSUInteger i;
        for (i = 0; i < count; i++) {
            SLColumnSpec spec = columnSpecs(i, NULL);
            if ([spec.identifier isEqual:identifier]) {
                NSTableColumn *c = [self makeColumn:spec];
                NSNumber *w = widths[identifier];
                if ([w respondsToSelector:@selector(doubleValue)] && [w doubleValue] >= 24) {
                    [c setWidth:[w doubleValue]];
                }
                [self.songTable addTableColumn:c];
            }
        }
    }
    if ([self groupsByAlbum]) {
        [self showAlbumColumn:YES];
    }
    [self.songTable setHeaderView:[self.songTable headerView]];
    [[self.songTable headerView] setMenu:[self columnMenu]];
}

- (BOOL)groupsByAlbum
{
    SLSourceKind kind = self.selectedSource.kind;
    return self.viewMode == SLViewModeAlbum && kind != SLSourceRadio && kind != SLSourcePodcasts;
}

- (void)showAlbumColumn:(BOOL)show
{
    SLSongTableView *table = self.songTable;
    NSTableColumn *column = [table tableColumnWithIdentifier:kAlbumColumn];
    if (show && column == nil) {
        column = [[NSTableColumn alloc] initWithIdentifier:kAlbumColumn];
        [[column headerCell] setStringValue:@"Album"];
        [column setWidth:kAlbumColumnWidth];
        [column setMinWidth:kAlbumColumnWidth];
        [column setMaxWidth:kAlbumColumnWidth];
        [column setEditable:NO];
        [column setResizingMask:NSTableColumnNoResizing];
        [table addTableColumn:column];
        [table moveColumn:[table numberOfColumns] - 1 toColumn:0];
    } else if (!show && column) {
        [table removeTableColumn:column];
    }
    [table setGroupColumnIdentifier:show ? kAlbumColumn : nil];
    [table setNeedsDisplay:YES];
}

- (void)saveColumnSettings
{
    NSMutableDictionary *widths = [NSMutableDictionary dictionary];
    for (NSTableColumn *c in [self.songTable tableColumns]) {
        if (![[c identifier] isEqual:kAlbumColumn]) {
            widths[[c identifier]] = @([c width]);
        }
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:[self visibleColumnIdentifiers] forKey:kColumnsDefault];
    [defaults setObject:widths forKey:kWidthsDefault];
}

- (NSMenu *)columnMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Columns"];
    NSUInteger count = 0;
    columnSpecs(0, &count);
    NSArray *visible = [self visibleColumnIdentifiers];
    NSUInteger i;
    for (i = 0; i < count; i++) {
        SLColumnSpec spec = columnSpecs(i, NULL);
        if ([spec.identifier isEqual:SLColumnName]) {
            continue;   // the list without names would say nothing
        }
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:[NSString stringWithUTF8String:spec.title]
                                           action:@selector(toggleColumn:) keyEquivalent:@""];
        [item setTarget:self];
        [item setRepresentedObject:spec.identifier];
        [item setState:[visible containsObject:spec.identifier] ? NSOnState : NSOffState];
    }
    return menu;
}

- (void)toggleColumn:(NSMenuItem *)sender
{
    NSString *identifier = [sender representedObject];
    NSMutableArray *ids = [[self visibleColumnIdentifiers] mutableCopy];
    if ([ids containsObject:identifier]) {
        [ids removeObject:identifier];
    } else {
        [ids addObject:identifier];
    }
    [self saveColumnSettings];
    [[NSUserDefaults standardUserDefaults] setObject:ids forKey:kColumnsDefault];
    [self loadColumnSettings];
    [self updateSortIndicator];
    [self.songTable reloadData];
}

- (void)updateSortIndicator
{
    for (NSTableColumn *c in [self.songTable tableColumns]) {
        BOOL sorted = [[c identifier] isEqual:self.sortKey];
        NSImage *indicator = nil;
        if (sorted) {
            indicator = [NSImage imageNamed:self.sortAscending ? @"NSAscendingSortIndicator"
                                                               : @"NSDescendingSortIndicator"];
        }
        [self.songTable setIndicatorImage:indicator inTableColumn:c];
        if (sorted) {
            [self.songTable setHighlightedTableColumn:c];
        }
    }
}

- (void)tableView:(NSTableView *)table didClickTableColumn:(NSTableColumn *)column
{
    if (table != self.songTable || [[column identifier] isEqual:kPlayingColumn]
        || [[column identifier] isEqual:kAlbumColumn]) {
        return;
    }
    NSString *key = [column identifier];
    if ([key isEqual:SLColumnPlaylistOrder] && self.selectedSource.playlist == nil) {
        return;
    }
    if ([key isEqual:self.sortKey]) {
        self.sortAscending = !self.sortAscending;
    } else {
        self.sortKey = key;
        // Numbers people rank read best from the top
        self.sortAscending = !([key isEqual:SLColumnRating] || [key isEqual:SLColumnPlayCount]
                               || [key isEqual:SLColumnLastPlayed] || [key isEqual:SLColumnDateAdded]);
    }
    [self refilter];
}

#pragma mark - Filling

- (void)reloadSongs
{
    SLSourceItem *source = self.selectedSource;
    SLLibrary *lib = [self library];
    switch (source.kind) {
    case SLSourceMusic:
        self.sourceTracks = [lib musicTracks];
        break;
    case SLSourcePlaylist:
    case SLSourceSmartPlaylist:
    case SLSourceFolder:
        self.sourceTracks = [lib tracksOfPlaylist:source.playlist];
        break;
    default:
        self.sourceTracks = @[];
        break;
    }
    [self refilter];
}

- (NSSet *)selectedValuesOfBrowser:(NSUInteger)column
{
    NSTableView *t = self.browserTables[column];
    NSIndexSet *rows = [t selectedRowIndexes];
    if ([rows count] == 0 || [rows containsIndex:0]) {
        return nil;
    }
    NSArray *values = self.browserValues[column];
    NSMutableSet *set = [NSMutableSet set];
    [rows enumerateIndexesUsingBlock:^(NSUInteger row, BOOL *stop) {
        if (row - 1 < [values count]) {
            [set addObject:values[row - 1]];
        }
    }];
    return set;
}

- (NSSet *)keep:(NSSet *)chosen among:(NSArray *)values
{
    if (chosen == nil) {
        return nil;
    }
    NSMutableSet *kept = [chosen mutableCopy];
    [kept intersectSet:[NSSet setWithArray:values]];
    return [kept count] > 0 ? kept : nil;
}

- (void)showBrowserColumn:(NSUInteger)column values:(NSArray *)values chosen:(NSSet *)chosen
                 updating:(NSMutableArray *)allValues
{
    allValues[column] = values;
    NSTableView *t = self.browserTables[column];
    [t reloadData];
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    if (chosen) {
        [values enumerateObjectsUsingBlock:^(id v, NSUInteger i, BOOL *stop) {
            if ([chosen containsObject:v]) {
                [rows addIndex:i + 1];
            }
        }];
    }
    if ([rows count] == 0) {
        [rows addIndex:0];
    }
    [t selectRowIndexes:rows byExtendingSelection:NO];
}

- (NSArray *)browserColumnOrder
{
    if (self.browserShowsComposer) {
        return @[@(SLBrowserGenre), @(SLBrowserComposer), @(SLBrowserArtist), @(SLBrowserAlbum)];
    }
    return @[@(SLBrowserGenre), @(SLBrowserArtist), @(SLBrowserAlbum)];
}

- (void)refilter
{
    NSArray *selected = [self tracksForRows:[self.songTable selectedRowIndexes]];
    NSArray *tracks = SLFilterTracksInScope(self.sourceTracks, [self.searchField stringValue],
                                            self.searchScope);
    if (self.showingDuplicates) {
        tracks = SLDuplicateTracks(tracks);
    }

    BOOL songs = self.selectedSource.kind != SLSourceRadio && self.selectedSource.kind != SLSourcePodcasts;
    if (self.browserWanted && songs) {
        NSMutableArray *allValues = [self.browserValues mutableCopy];
        // The tables read the values as each column is shown
        self.browserValues = allValues;
        // Each column offers what the columns before it leave
        for (NSNumber *n in [self browserColumnOrder]) {
            SLBrowserColumn column = (SLBrowserColumn)[n integerValue];
            NSArray *values = SLBrowserValues(tracks, column);
            NSSet *chosen = [self keep:[self selectedValuesOfBrowser:column] among:values];
            [self showBrowserColumn:column values:values chosen:chosen updating:allValues];
            self.browserValues = allValues;
            tracks = SLTracksInBrowserColumn(tracks, column, chosen);
        }
    }
    self.displayedTracks = SLSortTracks(tracks, self.sortKey, self.sortAscending);
    self.albums = SLAlbumsOfTracks(self.displayedTracks);
    if ([self groupsByAlbum]) {
        // Each album's songs together, in the order of the sort; laid out
        // once here, so drawing and clicks only look rows up
        NSUInteger plain = [self albumRowsNeededWithCover:YES];
        NSUInteger captioned = [self albumRowsNeededWithCover:NO];
        self.albumLayout = [[SLAlbumRowLayout alloc] initWithGroups:self.albums
                                                        minimumRows:^NSUInteger (id album) {
            return [[album artworkTrack] hasArtwork] ? plain : captioned;
        }];
        self.displayedTracks = self.albumLayout.tracks;
        self.songRows = self.albumLayout.rows;
    } else {
        self.albumLayout = nil;
        self.songRows = self.displayedTracks;
    }
    [self.songTable reloadData];
    [self updateSortIndicator];

    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    NSSet *keep = [NSSet setWithArray:selected];
    [self.songRows enumerateObjectsUsingBlock:^(id t, NSUInteger i, BOOL *stop) {
        if ([keep containsObject:t]) {
            [rows addIndex:i];
        }
    }];
    [self.songTable selectRowIndexes:rows byExtendingSelection:NO];

    [self.gridView setAlbums:self.albums];
    if ([self.viewState showsFlow] || self.viewMode == SLViewModeFlow) {
        [self reloadFlow];
    }
    [self updateView];
}

- (NSArray *)tracksForRows:(NSIndexSet *)rows
{
    NSMutableArray *tracks = [NSMutableArray array];
    NSArray *shown = self.songRows;
    [rows enumerateIndexesUsingBlock:^(NSUInteger row, BOOL *stop) {
        if (row < [shown count] && shown[row] != [NSNull null]) {
            [tracks addObject:shown[row]];
        }
    }];
    return tracks;
}

- (NSUInteger)albumRowsNeededWithCover:(BOOL)cover
{
    CGFloat pitch = [self.songTable rowHeight] + [self.songTable intercellSpacing].height;
    CGFloat height = kAlbumColumnWidth + (cover ? 0 : kAlbumCaptionHeight);
    return (NSUInteger)ceil(height / MAX(1, pitch));
}

- (void)selectTrackInList:(SLTrack *)track
{
    NSUInteger row = [self.songRows indexOfObjectIdenticalTo:track];
    if (row == NSNotFound) {
        return;
    }
    [self.songTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self.songTable scrollRowToVisible:row];
    [self.window makeFirstResponder:self.songTable];
}

#pragma mark - Playing

- (void)playSelectionOrList
{
    NSArray *selected = [self selectedTracks];
    SLTrack *start = [selected firstObject] ?: [self.displayedTracks firstObject];
    if (start == nil || ![self ensureFileOfTrack:start]) {
        return;
    }
    if ([self.viewState showsGrid] && [selected count] > 0) {
        // In the grid, an album is what is chosen and what plays
        [self.playback playTracks:selected startingAt:start source:self.selectedSource];
        return;
    }
    [self.playback playTracks:self.displayedTracks startingAt:start source:self.selectedSource];
}

#pragma mark - Missing files

// A song whose file is gone cannot play: the listener is offered to find
// it.  NO if it is still missing.
- (BOOL)ensureFileOfTrack:(SLTrack *)track
{
    NSString *path = [track path];
    if (path == nil || [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        if (track.missing) {
            track.missing = NO;
            [self.songTable setNeedsDisplay:YES];
        }
        return YES;
    }
    track.missing = YES;
    [self.songTable setNeedsDisplay:YES];
    return [self locateTrack:track];
}

- (BOOL)locateTrack:(SLTrack *)track
{
    NSString *oldPath = [track path];
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:@"The song \"%@\" could not be found.",
                           [track displayName]]];
    [alert setInformativeText:[NSString stringWithFormat:
        @"Its file was at %@.\n\nIf it moved, locate it; songs missing from the same folder are then looked for there too.",
        oldPath]];
    [alert addButtonWithTitle:@"Locate..."];
    [alert addButtonWithTitle:@"Cancel"];
    if ([alert runModal] != NSAlertFirstButtonReturn) {
        return NO;
    }
    // The open panel starts as near the old place as still exists
    NSString *start = [oldPath stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    while ([start length] > 1 && ![fm fileExistsAtPath:start]) {
        start = [start stringByDeletingLastPathComponent];
    }
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setCanChooseFiles:YES];
    [open setCanChooseDirectories:NO];
    [open setAllowsMultipleSelection:NO];
    [open setTitle:[NSString stringWithFormat:@"Locate \"%@\"", [track displayName]]];
    if ([open runModalForDirectory:start file:[oldPath lastPathComponent] types:nil] != NSOKButton) {
        return NO;
    }
    NSString *newPath = [[open filenames] firstObject];
    SLLibrary *library = [self library];
    if (![library setLocation:[[NSURL fileURLWithPath:newPath] absoluteString] ofTrack:track]) {
        NSRunAlertPanel(@"That file is another song's", @"%@ is in the library already.",
                        @"OK", nil, nil, [newPath lastPathComponent]);
        return NO;
    }
    track.missing = NO;
    NSString *oldFolder = nil, *newFolder = nil;
    SLFoldersOfMove(oldPath, newPath, &oldFolder, &newFolder);
    NSArray *found = [library relocateMissingTracksFrom:oldFolder to:newFolder exists:^BOOL(NSString *p) {
        return [fm fileExistsAtPath:p];
    }];
    if ([found count] > 0) {
        NSRunAlertPanel(@"Other missing songs were found",
                        @"%lu more songs were found in %@.", @"OK", nil, nil,
                        (unsigned long)[found count], newFolder);
    }
    [self.songTable setNeedsDisplay:YES];
    return YES;
}

- (void)songDoubleClicked:(id)sender
{
    if ([self.songTable clickedRow] >= 0) {
        [self playSelectionOrList];
    }
}

#pragma mark - Context menu

- (NSMenu *)songContextMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Song"];
    [[menu addItemWithTitle:@"Play" action:@selector(playSelectedFromMenu:) keyEquivalent:@""] setTarget:self];
    [[menu addItemWithTitle:@"Play Next" action:@selector(playNext:) keyEquivalent:@""] setTarget:self];
    [[menu addItemWithTitle:@"Add to Coming Up" action:@selector(addToComingUp:) keyEquivalent:@""]
     setTarget:self];
    [menu addItem:[NSMenuItem separatorItem]];
    [[menu addItemWithTitle:@"Get Info" action:@selector(getInfo:) keyEquivalent:@""] setTarget:self];
    NSMenuItem *rating = (NSMenuItem *)[menu addItemWithTitle:@"Rating" action:NULL keyEquivalent:@""];
    NSMenu *stars = [[NSMenu alloc] initWithTitle:@"Rating"];
    NSInteger i;
    for (i = 0; i <= 5; i++) {
        NSString *title = i == 0 ? @"None" : [@"" stringByPaddingToLength:(NSUInteger)i
                                                                  withString:@"\u2605" startingAtIndex:0];
        NSMenuItem *item = (NSMenuItem *)[stars addItemWithTitle:title action:@selector(setRatingFromMenu:) keyEquivalent:@""];
        [item setTag:i];
        [item setTarget:self];
    }
    [rating setSubmenu:stars];
    [menu addItem:[NSMenuItem separatorItem]];
    [[menu addItemWithTitle:@"New Playlist from Selection" action:@selector(newPlaylistFromSelection:)
              keyEquivalent:@""] setTarget:self];
    [[menu addItemWithTitle:@"Delete" action:@selector(delete:) keyEquivalent:@""] setTarget:self];
    return menu;
}

- (void)playSelectedFromMenu:(id)sender
{
    [self playSelectionOrList];
}

- (IBAction)playNext:(id)sender
{
    [self.playback queueTracks:[self selectedTracks] next:YES];
}

- (IBAction)addToComingUp:(id)sender
{
    [self.playback queueTracks:[self selectedTracks] next:NO];
}

#pragma mark - NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    if (table == self.songTable) {
        return (NSInteger)[self.songRows count];
    }
    NSUInteger column = [self.browserTables indexOfObjectIdenticalTo:table];
    if (column != NSNotFound) {
        return (NSInteger)[self.browserValues[column] count] + 1;
    }
    return [self numberOfRowsInStreamTable:table];
}

- (NSString *)textForTrack:(SLTrack *)t column:(NSString *)key row:(NSInteger)row
{
    static NSDateFormatter *dates;
    if (dates == nil) {
        dates = [[NSDateFormatter alloc] init];
        [dates setDateFormat:@"M/d/yy h:mm a"];
    }
    if ([key isEqual:SLColumnPlaylistOrder]) {
        // Grouped, the rows are no longer the songs' places in the list
        NSUInteger place = self.albumLayout ? [self.albumLayout trackIndexOfRow:(NSUInteger)row] + 1
                                            : (NSUInteger)row + 1;
        return [NSString stringWithFormat:@"%lu", (unsigned long)place];
    }
    if ([key isEqual:SLColumnName]) {
        return [t displayName];
    }
    if ([key isEqual:SLColumnTime]) {
        return t.totalTime > 0 ? SLFormatTime(t.totalTime / 1000.0) : @"";
    }
    if ([key isEqual:SLColumnTrackNumber] || [key isEqual:SLColumnDiscNumber]) {
        BOOL track = [key isEqual:SLColumnTrackNumber];
        NSInteger n = track ? t.trackNumber : t.discNumber;
        NSInteger of = track ? t.trackCount : t.discCount;
        if (n <= 0) {
            return @"";
        }
        return of > 0 ? [NSString stringWithFormat:@"%ld of %ld", (long)n, (long)of]
                      : [NSString stringWithFormat:@"%ld", (long)n];
    }
    if ([key isEqual:SLColumnPlayCount]) {
        return t.playCount > 0 ? [NSString stringWithFormat:@"%ld", (long)t.playCount] : @"";
    }
    if ([key isEqual:SLColumnSkipCount]) {
        return t.skipCount > 0 ? [NSString stringWithFormat:@"%ld", (long)t.skipCount] : @"";
    }
    if ([key isEqual:SLColumnBPM]) {
        return t.bpm > 0 ? [NSString stringWithFormat:@"%ld", (long)t.bpm] : @"";
    }
    if ([key isEqual:SLColumnLastSkipped]) {
        return t.skipDate ? [dates stringFromDate:t.skipDate] : @"";
    }
    if ([key isEqual:SLColumnYear]) {
        return t.year > 0 ? [NSString stringWithFormat:@"%ld", (long)t.year] : @"";
    }
    if ([key isEqual:SLColumnBitRate]) {
        return t.bitRate > 0 ? [NSString stringWithFormat:@"%ld kbps", (long)t.bitRate] : @"";
    }
    if ([key isEqual:SLColumnSampleRate]) {
        return t.sampleRate > 0 ? [NSString stringWithFormat:@"%.1f kHz", t.sampleRate / 1000.0] : @"";
    }
    if ([key isEqual:SLColumnSize]) {
        return t.size > 0 ? SLFormatSize(t.size) : @"";
    }
    if ([key isEqual:SLColumnLastPlayed]) {
        return t.playDate ? [dates stringFromDate:t.playDate] : @"";
    }
    if ([key isEqual:SLColumnDateAdded]) {
        return t.dateAdded ? [dates stringFromDate:t.dateAdded] : @"";
    }
    id value = [t valueForKey:key];
    return [value isKindOfClass:[NSString class]] ? value : @"";
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (table == self.songTable) {
        if (row < 0 || (NSUInteger)row >= [self.songRows count]
            || self.songRows[row] == [NSNull null]) {
            return nil;
        }
        SLTrack *t = self.songRows[row];
        NSString *key = [column identifier];
        if ([key isEqual:kAlbumColumn]) {
            return nil;
        }
        if ([key isEqual:kPlayingColumn]) {
            static NSImage *speaker;
            if (speaker == nil) {
                speaker = [SLGlyphs imageNamed:@"speaker" size:12 color:nil];
            }
            if (t.missing) {
                return [SLGlyphs imageNamed:@"missing" size:12 color:nil];
            }
            return t == [self.playback currentTrack] ? speaker : nil;
        }
        if ([key isEqual:SLColumnRating]) {
            return @([t stars]);
        }
        return [self textForTrack:t column:key row:row];
    }
    NSUInteger browser = [self.browserTables indexOfObjectIdenticalTo:table];
    if (browser != NSNotFound) {
        NSArray *values = self.browserValues[browser];
        if (row == 0) {
            NSArray *plural = @[@"Genres", @"Artists", @"Albums", @"Composers"];
            NSArray *singular = @[@"Genre", @"Artist", @"Album", @"Composer"];
            return [NSString stringWithFormat:@"All (%lu %@)", (unsigned long)[values count],
                    [values count] == 1 ? singular[browser] : plural[browser]];
        }
        return (NSUInteger)row - 1 < [values count] ? values[row - 1] : nil;
    }
    return [self streamTable:table valueForColumn:column row:row];
}

- (void)tableView:(NSTableView *)table willDisplayCell:(id)cell
   forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if ([self.browserTables indexOfObjectIdenticalTo:table] != NSNotFound
        && [cell respondsToSelector:@selector(setFont:)]) {
        [cell setFont:row == 0 ? [NSFont boldSystemFontOfSize:11] : [NSFont systemFontOfSize:11]];
    }
    if (table == self.songTable && [cell respondsToSelector:@selector(setTextColor:)]) {
        id t = (NSUInteger)row < [self.songRows count] ? self.songRows[row] : nil;
        NSString *path = t == [NSNull null] ? nil : [t path];
        // A song whose file is gone reads as gray
        BOOL missing = path && ![[NSFileManager defaultManager] fileExistsAtPath:path];
        [cell setTextColor:missing ? [NSColor grayColor] : [NSColor blackColor]];
    }
}

- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    return NO;
}

// The rows that pad an album to its cover hold no song
- (BOOL)tableView:(NSTableView *)table shouldSelectRow:(NSInteger)row
{
    if (table != self.songTable) {
        return YES;
    }
    return row >= 0 && (NSUInteger)row < [self.songRows count] && self.songRows[row] != [NSNull null];
}

#pragma mark - Album view

- (NSRange)songTableView:(SLSongTableView *)table rowsOfGroupAtRow:(NSInteger)row
{
    SLAlbumRowLayout *layout = self.albumLayout;
    NSUInteger group = row >= 0 ? [layout groupOfRow:(NSUInteger)row] : NSNotFound;
    return group == NSNotFound ? NSMakeRange(NSNotFound, 0) : [layout rowsOfGroup:group];
}

- (SLAlbum *)albumAtRow:(NSInteger)row
{
    NSUInteger group = row >= 0 ? [self.albumLayout groupOfRow:(NSUInteger)row] : NSNotFound;
    return group == NSNotFound ? nil : self.albumLayout.groups[group];
}

- (void)songTableView:(SLSongTableView *)table drawGroupAtRow:(NSInteger)row inRect:(NSRect)rect
{
    SLAlbum *album = [self albumAtRow:row];
    if (album == nil) {
        return;
    }
    CGFloat side = NSWidth(rect) - 2 * kAlbumCoverMargin;
    NSRect cover = NSMakeRect(NSMinX(rect) + kAlbumCoverMargin, NSMinY(rect) + kAlbumCoverMargin,
                              side, side);
    SLTrack *art = [album artworkTrack];
    NSImage *image = [art hasArtwork] ? [self.store thumbnailForTrack:art] : nil;
    BOOL caption = image == nil;
    if (image == nil) {
        image = [self.store placeholderArtwork];
        // Without a cover the album is named under the generic picture
        cover = NSInsetRect(cover, 14, 14);
        cover.origin.y = NSMinY(rect) + kAlbumCoverMargin;
    }
    NSSize size = [image size];
    [image drawInRect:cover fromRect:NSMakeRect(0, 0, size.width, size.height)
            operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
    if (!caption) {
        return;
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:NSCenterTextAlignment];
    [style setLineBreakMode:NSLineBreakByTruncatingTail];
    NSDictionary *bold = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:10],
                           NSParagraphStyleAttributeName: style};
    NSDictionary *plain = @{NSFontAttributeName: [NSFont systemFontOfSize:10],
                            NSForegroundColorAttributeName: [NSColor darkGrayColor],
                            NSParagraphStyleAttributeName: style};
    CGFloat y = NSMaxY(cover) + 3;
    NSRect line = NSMakeRect(NSMinX(rect) + 4, y, NSWidth(rect) - 8, 13);
    if (NSMaxY(line) <= NSMaxY(rect)) {
        [([album.title length] ? album.title : @"Unknown Album") drawInRect:line withAttributes:bold];
    }
    line.origin.y += 13;
    if (NSMaxY(line) <= NSMaxY(rect)) {
        [([album.artist length] ? album.artist : @"Unknown Artist") drawInRect:line withAttributes:plain];
    }
}

- (void)songTableView:(SLSongTableView *)table clickedGroupAtRow:(NSInteger)row count:(NSInteger)count
{
    SLAlbum *album = [self albumAtRow:row];
    if (album == nil) {
        return;
    }
    if (count >= 2) {
        if ([self ensureFileOfTrack:[album.tracks firstObject]]) {
            [self.playback playTracks:album.tracks startingAt:[album.tracks firstObject]
                               source:self.selectedSource];
        }
        return;
    }
    // An album's songs come first in its rows, the padding after them
    NSRange rows = [self songTableView:table rowsOfGroupAtRow:row];
    rows.length = [album.tracks count];
    [table selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:rows] byExtendingSelection:NO];
}

- (void)tableViewSelectionDidChange:(NSNotification *)n
{
    NSTableView *table = [n object];
    if (table == self.songTable) {
        [self syncFlowToSelection];
        [self updateView];
        return;
    }
    if ([self.browserTables indexOfObjectIdenticalTo:table] != NSNotFound) {
        if (!self.refilteringBrowser) {
            self.refilteringBrowser = YES;
            [self refilter];
            self.refilteringBrowser = NO;
        }
        return;
    }
    [self streamTableSelectionDidChange:table];
}

#pragma mark - Dragging songs

- (void)writeTracks:(NSArray *)tracks toPasteboard:(NSPasteboard *)pboard
{
    NSMutableArray *paths = [NSMutableArray array];
    for (SLTrack *t in tracks) {
        if ([t path]) {
            [paths addObject:[t path]];
        }
    }
    [pboard declareTypes:@[SLTrackIDsPboardType, NSFilenamesPboardType] owner:nil];
    [pboard setPropertyList:[tracks valueForKey:@"trackID"] forType:SLTrackIDsPboardType];
    [pboard setPropertyList:paths forType:NSFilenamesPboardType];
}

- (NSArray *)tracksFromPasteboard:(NSPasteboard *)pboard
{
    if (![[pboard types] containsObject:SLTrackIDsPboardType]) {
        return @[];
    }
    NSMutableArray *tracks = [NSMutableArray array];
    for (id n in [pboard propertyListForType:SLTrackIDsPboardType]) {
        SLTrack *t = [[self library] trackWithID:[n integerValue]];
        if (t) {
            [tracks addObject:t];
        }
    }
    return tracks;
}

- (BOOL)tableView:(NSTableView *)table writeRowsWithIndexes:(NSIndexSet *)rows
     toPasteboard:(NSPasteboard *)pboard
{
    if (table != self.songTable || [rows count] == 0) {
        return NO;
    }
    [self writeTracks:[self tracksForRows:rows] toPasteboard:pboard];
    self.draggedRows = rows;
    return YES;
}

- (BOOL)canReorderPlaylist
{
    return self.selectedSource.kind == SLSourcePlaylist && self.albumLayout == nil
        && [self.sortKey isEqual:SLColumnPlaylistOrder] && self.sortAscending
        && [[self.searchField stringValue] length] == 0
        && [self.displayedTracks count] == [self.sourceTracks count];
}

- (NSDragOperation)tableView:(NSTableView *)table validateDrop:(id<NSDraggingInfo>)info
                 proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)op
{
    if (table != self.songTable) {
        return NSDragOperationNone;
    }
    NSPasteboard *pboard = [info draggingPasteboard];
    BOOL own = [info draggingSource] == self.songTable;
    BOOL playlist = self.selectedSource.kind == SLSourcePlaylist;
    if (own && !(playlist && [self canReorderPlaylist])) {
        return NSDragOperationNone;
    }
    if (self.albumLayout && !own) {
        // Grouped by album there is no place between songs: drops append
        [table setDropRow:-1 dropOperation:NSTableViewDropOn];
    } else {
        [table setDropRow:row dropOperation:NSTableViewDropAbove];
    }
    if (own) {
        return NSDragOperationMove;
    }
    if ([[pboard types] containsObject:SLTrackIDsPboardType]) {
        return playlist ? NSDragOperationCopy : NSDragOperationNone;
    }
    if ([[pboard types] containsObject:NSFilenamesPboardType]
        && self.selectedSource.kind != SLSourceSmartPlaylist) {
        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}

- (BOOL)tableView:(NSTableView *)table acceptDrop:(id<NSDraggingInfo>)info
              row:(NSInteger)row dropOperation:(NSTableViewDropOperation)op
{
    NSPasteboard *pboard = [info draggingPasteboard];
    SLPlaylist *playlist = self.selectedSource.kind == SLSourcePlaylist ? self.selectedSource.playlist : nil;
    if ([info draggingSource] == self.songTable && playlist && self.draggedRows) {
        SLUndoRegisterPlaylistChange([self library], playlist, @"Move Songs");
        [[self library] moveRows:self.draggedRows inPlaylist:playlist toIndex:(NSUInteger)row];
        self.draggedRows = nil;
        return YES;
    }
    if (row < 0 || self.albumLayout) {
        row = (NSInteger)[self.sourceTracks count];
    }
    NSArray *tracks = [self tracksFromPasteboard:pboard];
    if ([tracks count] > 0 && playlist) {
        SLUndoRegisterPlaylistChange([self library], playlist, @"Add to Playlist");
        [[self library] addTracks:tracks toPlaylist:playlist atIndex:(NSUInteger)row];
        return YES;
    }
    NSArray *files = [pboard propertyListForType:NSFilenamesPboardType];
    if ([files count] > 0) {
        [self.importer addPaths:files toPlaylist:playlist];
        return YES;
    }
    return NO;
}

#pragma mark - Album Flow

- (NSUInteger)numberOfItemsInItemFlowView:(ItemFlowView *)view
{
    return [self.albums count];
}

- (NSImage *)itemFlowView:(ItemFlowView *)view imageAtIndex:(NSUInteger)index
{
    return index < [self.albums count] ? [self.store thumbnailForAlbum:self.albums[index]] : nil;
}

- (void)reloadFlow
{
    self.suppressFlowSelection = YES;
    [self.flowView setItemCount:[self.albums count]];
    [self.flowView reloadData];
    self.suppressFlowSelection = NO;
    [self syncFlowToSelection];
    [self loadFlowCovers];
    [self updateFlowCaption];
}

// Of thousands of albums only those near the front are ever seen; their
// covers are made into textures as the carousel turns
- (void)loadFlowCovers
{
    NSRange range = SLCoverRange([self.flowView selectedIndex], [self.albums count], 12);
    // Thumbnails are drawn here, before the carousel makes its GL context
    // current: drawn while that context is current they come out empty
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
        [self itemFlowView:self.flowView imageAtIndex:i];
    }
    if (range.length > 0) {
        [self.flowView updateTexturesForIndices:[NSIndexSet indexSetWithIndexesInRange:range]];
    }
}

- (void)updateFlowCaption
{
    NSUInteger i = [self.flowView selectedIndex];
    if (i >= [self.albums count]) {
        [self.flowCaption setStringValue:@""];
        return;
    }
    SLAlbum *album = self.albums[i];
    NSString *title = [album.title length] ? album.title : @"Unknown Album";
    NSString *artist = [album.artist length] ? album.artist : @"Unknown Artist";
    [self.flowCaption setStringValue:[NSString stringWithFormat:@"%@\n%@", title, artist]];
}

- (void)itemFlowView:(ItemFlowView *)view didSelectItemAtIndex:(NSUInteger)index
{
    [self updateFlowCaption];
    [self loadFlowCovers];
    if (self.suppressFlowSelection || index >= [self.albums count]) {
        return;
    }
    // Browsing the covers walks the list along: the album's songs are chosen
    SLAlbum *album = self.albums[index];
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (SLTrack *t in album.tracks) {
        NSUInteger row = [self.songRows indexOfObjectIdenticalTo:t];
        if (row != NSNotFound) {
            [rows addIndex:row];
        }
    }
    self.suppressFlowSelection = YES;
    [self.songTable selectRowIndexes:rows byExtendingSelection:NO];
    if ([rows count] > 0) {
        [self.songTable scrollRowToVisible:[rows lastIndex]];
        [self.songTable scrollRowToVisible:[rows firstIndex]];
    }
    self.suppressFlowSelection = NO;
}

- (void)syncFlowToSelection
{
    if (self.suppressFlowSelection || ![self.viewState showsFlow]) {
        return;
    }
    NSArray *selected = [self tracksForRows:[self.songTable selectedRowIndexes]];
    SLTrack *track = [selected firstObject] ?: [self.playback currentTrack];
    if (track == nil) {
        return;
    }
    NSUInteger i;
    for (i = 0; i < [self.albums count]; i++) {
        if ([[self.albums[i] tracks] indexOfObjectIdenticalTo:track] != NSNotFound) {
            if ([self.flowView selectedIndex] != i) {
                self.suppressFlowSelection = YES;
                [self.flowView setSelectedIndex:i];
                self.suppressFlowSelection = NO;
                [self loadFlowCovers];
            }
            [self updateFlowCaption];
            return;
        }
    }
}

#pragma mark - Album grid

- (NSImage *)albumGridView:(SLAlbumGridView *)view imageForAlbumAtIndex:(NSUInteger)index
{
    return index < [self.albums count] ? [self.store thumbnailForAlbum:self.albums[index]] : nil;
}

- (void)albumGridView:(SLAlbumGridView *)view didSelectAlbumAtIndex:(NSUInteger)index
{
    [self updateView];
}

- (void)albumGridView:(SLAlbumGridView *)view playAlbumAtIndex:(NSUInteger)index
{
    if (index < [self.albums count]) {
        NSArray *tracks = [self.albums[index] tracks];
        [self.playback playTracks:tracks startingAt:[tracks firstObject] source:self.selectedSource];
    }
}

@end
