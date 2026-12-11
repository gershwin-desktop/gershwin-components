/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLUndo.h"
#import "SLLibrary.h"
#import "SLPlaylist.h"
#import "SLImporter.h"
#import "SLGlyphs.h"
#import "SLImageTextCell.h"

@implementation SLMainWindowController (Sources)

- (SLSourceItem *)itemWithKind:(SLSourceKind)kind title:(NSString *)title
{
    SLSourceItem *item = [[SLSourceItem alloc] init];
    item.kind = kind;
    item.title = title;
    return item;
}

- (SLSourceItem *)groupWithTitle:(NSString *)title
{
    SLSourceItem *group = [[SLSourceItem alloc] init];
    group.group = YES;
    group.title = title;
    group.children = [NSMutableArray array];
    return group;
}

- (void)buildSourceList
{
    SLSourceItem *library = [self groupWithTitle:@"LIBRARY"];
    [library.children addObject:[self itemWithKind:SLSourceMusic title:@"Music"]];
    [library.children addObject:[self itemWithKind:SLSourcePodcasts title:@"Podcasts"]];
    [library.children addObject:[self itemWithKind:SLSourceRadio title:@"Radio"]];
    SLSourceItem *playlists = [self groupWithTitle:@"PLAYLISTS"];
    self.sourceGroups = [NSMutableArray arrayWithObjects:library, playlists, nil];
    [self fillPlaylists];
    [self.sourceList reloadData];
    for (SLSourceItem *group in self.sourceGroups) {
        [self.sourceList expandItem:group];
    }
}

// Smart playlists first, then the others, each in the order made, as the
// rules lists stand apart from what the user put together by hand
- (void)fillPlaylists
{
    SLSourceItem *group = self.sourceGroups[1];
    NSMutableDictionary *existing = [NSMutableDictionary dictionary];
    for (SLSourceItem *item in group.children) {
        existing[@(item.playlist.playlistID)] = item;
    }
    NSMutableArray *smart = [NSMutableArray array];
    NSMutableArray *plain = [NSMutableArray array];
    for (SLPlaylist *p in [[self library] playlists]) {
        // The same item object for the same playlist, so the selection
        // and the playing source survive a reload
        SLSourceItem *item = existing[@(p.playlistID)];
        if (item == nil || item.playlist != p) {
            item = [self itemWithKind:[p isSmart] ? SLSourceSmartPlaylist : SLSourcePlaylist
                                title:p.name];
            item.playlist = p;
        }
        item.kind = [p isSmart] ? SLSourceSmartPlaylist : SLSourcePlaylist;
        item.title = p.name;
        [([p isSmart] ? smart : plain) addObject:item];
    }
    [group.children setArray:smart];
    [group.children addObjectsFromArray:plain];
}

- (void)reloadSources
{
    SLSourceItem *selected = self.selectedSource;
    [self fillPlaylists];
    [self.sourceList reloadData];
    for (SLSourceItem *group in self.sourceGroups) {
        [self.sourceList expandItem:group];
    }
    if (selected.playlist && ![[[self library] playlists] containsObject:selected.playlist]) {
        [self selectSourceItem:[self.sourceGroups[0] children][0]];
        return;
    }
    NSInteger row = [self.sourceList rowForItem:selected];
    if (row >= 0 && [self.sourceList selectedRow] != row) {
        [self.sourceList selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
}

- (SLSourceItem *)itemForPlaylist:(SLPlaylist *)playlist
{
    [self reloadSources];
    for (SLSourceItem *item in [self.sourceGroups[1] children]) {
        if (item.playlist == playlist) {
            return item;
        }
    }
    return nil;
}

- (SLPlaylist *)selectedPlaylist
{
    return self.selectedSource.playlist;
}

- (void)selectSourceItem:(SLSourceItem *)item
{
    if (item == nil || item.group) {
        return;
    }
    BOOL changed = item != self.selectedSource;
    self.selectedSource = item;
    NSInteger row = [self.sourceList rowForItem:item];
    if (row >= 0 && [self.sourceList selectedRow] != row) {
        [self.sourceList selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
    if (!changed) {
        return;
    }
    // Each source starts unsearched: the text belonged to the other one
    [self.searchField setStringValue:@""];
    self.showingDuplicates = NO;
    if (item.kind == SLSourceRadio || item.kind == SLSourcePodcasts) {
        self.sourceTracks = @[];
        self.displayedTracks = @[];
        self.albums = @[];
        [self reloadStreams];
        [self updateView];
        [self layoutContent];
        return;
    }
    // A playlist is shown in its own order; the library by artist
    if (item.kind == SLSourcePlaylist) {
        self.sortKey = SLColumnPlaylistOrder;
        self.sortAscending = YES;
    } else if ([self.sortKey isEqual:SLColumnPlaylistOrder]) {
        self.sortKey = SLColumnArtist;
        self.sortAscending = YES;
    }
    for (NSTableView *t in self.browserTables) {
        [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    }
    [self reloadSongs];
    [self.songTable scrollRowToVisible:0];
    [self layoutContent];
}

#pragma mark - NSOutlineViewDataSource

- (NSInteger)outlineView:(NSOutlineView *)outline numberOfChildrenOfItem:(id)item
{
    return item == nil ? (NSInteger)[self.sourceGroups count] : (NSInteger)[[item children] count];
}

- (id)outlineView:(NSOutlineView *)outline child:(NSInteger)index ofItem:(id)item
{
    return item == nil ? self.sourceGroups[index] : [item children][index];
}

- (BOOL)outlineView:(NSOutlineView *)outline isItemExpandable:(id)item
{
    return [item group];
}

- (id)outlineView:(NSOutlineView *)outline objectValueForTableColumn:(NSTableColumn *)column
           byItem:(id)item
{
    SLSourceItem *source = item;
    if (source.kind == SLSourcePodcasts && !source.group) {
        NSUInteger count = [[[self library] podcastTracks] count];
        return count > 0 ? [NSString stringWithFormat:@"%@ (%lu)", source.title, (unsigned long)count]
                         : source.title;
    }
    return source.title;
}

- (void)outlineView:(NSOutlineView *)outline setObjectValue:(id)value
     forTableColumn:(NSTableColumn *)column byItem:(id)item
{
    SLSourceItem *source = item;
    NSString *name = [[value description] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (source.playlist && [name length] > 0 && ![name isEqual:source.playlist.name]) {
        SLUndoRegisterPlaylistChange([self library], source.playlist, @"Rename Playlist");
        [[self library] renamePlaylist:source.playlist to:name];
    }
}

#pragma mark - NSOutlineViewDelegate

- (BOOL)outlineView:(NSOutlineView *)outline shouldEditTableColumn:(NSTableColumn *)column item:(id)item
{
    return [item playlist] != nil;
}

- (BOOL)outlineView:(NSOutlineView *)outline shouldSelectItem:(id)item
{
    return ![item group];
}

- (BOOL)outlineView:(NSOutlineView *)outline shouldCollapseItem:(id)item
{
    return NO;
}

- (void)outlineView:(NSOutlineView *)outline willDisplayCell:(id)cell
     forTableColumn:(NSTableColumn *)column item:(id)item
{
    SLSourceItem *source = item;
    [cell setFont:source.group ? [NSFont boldSystemFontOfSize:10] : [NSFont systemFontOfSize:12]];
    [cell setTextColor:source.group ? [NSColor colorWithCalibratedWhite:0.4 alpha:1]
                                    : [NSColor blackColor]];
    if (![cell isKindOfClass:[SLImageTextCell class]]) {
        return;
    }
    NSString *glyph = nil;
    if (!source.group) {
        switch (source.kind) {
        case SLSourceMusic:
            glyph = @"music";
            break;
        case SLSourcePodcasts:
            glyph = @"podcast";
            break;
        case SLSourceRadio:
            glyph = @"radio";
            break;
        case SLSourcePlaylist:
            glyph = @"playlist";
            break;
        case SLSourceSmartPlaylist:
            glyph = @"smart";
            break;
        }
    }
    [(SLImageTextCell *)cell setImage:glyph ? [self sourceIcon:glyph] : nil];
}

- (NSImage *)sourceIcon:(NSString *)glyph
{
    static NSMutableDictionary *icons;
    if (icons == nil) {
        icons = [NSMutableDictionary dictionary];
    }
    NSImage *image = icons[glyph];
    if (image == nil) {
        image = [SLGlyphs imageNamed:glyph size:16
                               color:[NSColor colorWithCalibratedRed:0.25 green:0.33 blue:0.45 alpha:1]];
        icons[glyph] = image;
    }
    return image;
}

- (void)outlineViewSelectionDidChange:(NSNotification *)n
{
    id item = [self.sourceList itemAtRow:[self.sourceList selectedRow]];
    if (item && item != self.selectedSource) {
        [self selectSourceItem:item];
    }
}

- (void)sourceDoubleClicked:(id)sender
{
    SLSourceItem *item = [self.sourceList itemAtRow:[self.sourceList clickedRow]];
    if (item.kind == SLSourceSmartPlaylist && item.playlist.smartRules) {
        [self editSmartPlaylist:sender];
    }
}

#pragma mark - Dropping on sources

- (NSDragOperation)outlineView:(NSOutlineView *)outline validateDrop:(id<NSDraggingInfo>)info
                  proposedItem:(id)item proposedChildIndex:(NSInteger)index
{
    SLSourceItem *target = item;
    NSPasteboard *pboard = [info draggingPasteboard];
    BOOL songs = [[pboard types] containsObject:SLTrackIDsPboardType];
    BOOL files = [[pboard types] containsObject:NSFilenamesPboardType];
    if (target.kind == SLSourcePlaylist && !target.group) {
        [outline setDropItem:target dropChildIndex:NSOutlineViewDropOnItemIndex];
        return NSDragOperationCopy;
    }
    if (target.kind == SLSourceMusic && !target.group && files) {
        [outline setDropItem:target dropChildIndex:NSOutlineViewDropOnItemIndex];
        return NSDragOperationCopy;
    }
    if (target == nil || (target.group && target == self.sourceGroups[1])) {
        // Below the playlists: a new playlist of what is dropped
        if (songs || files) {
            [outline setDropItem:nil dropChildIndex:NSOutlineViewDropOnItemIndex];
            return NSDragOperationCopy;
        }
    }
    return NSDragOperationNone;
}

- (BOOL)outlineView:(NSOutlineView *)outline acceptDrop:(id<NSDraggingInfo>)info
               item:(id)item childIndex:(NSInteger)index
{
    SLSourceItem *target = item;
    NSPasteboard *pboard = [info draggingPasteboard];
    NSArray *tracks = [self tracksFromPasteboard:pboard];
    NSArray *files = [[pboard types] containsObject:NSFilenamesPboardType]
        ? [pboard propertyListForType:NSFilenamesPboardType] : nil;
    SLPlaylist *playlist = target.playlist;
    if (target == nil || target.group) {
        SLLibrary *lib = [self library];
        playlist = [lib addPlaylistNamed:[lib uniquePlaylistName:@"untitled playlist"] smartRules:nil];
        SLUndoRegisterPlaylistCreation(lib, playlist, @"New Playlist");
    } else if ([tracks count] > 0) {
        SLUndoRegisterPlaylistChange([self library], playlist, @"Add to Playlist");
    }
    if ([tracks count] > 0) {
        if (playlist) {
            [[self library] addTracks:tracks toPlaylist:playlist atIndex:NSNotFound];
        }
        return YES;
    }
    if ([files count] > 0) {
        [self.importer addPaths:files toPlaylist:playlist];
        return YES;
    }
    return NO;
}

@end
