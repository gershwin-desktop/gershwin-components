/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLPodcastCenter.h"
#import "SLUndo.h"
#import "SLPlaybackController.h"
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
    SLSourceItem *library = [self groupWithTitle:NSLocalizedString(@"LIBRARY", nil)];
    [library.children addObject:[self itemWithKind:SLSourceMusic title:NSLocalizedString(@"Music", nil)]];
    [library.children addObject:[self itemWithKind:SLSourcePodcasts title:NSLocalizedString(@"Podcasts", nil)]];
    [library.children addObject:[self itemWithKind:SLSourceRadio title:NSLocalizedString(@"Radio", nil)]];
    [library.children addObject:[self itemWithKind:SLSourceComingUp title:NSLocalizedString(@"Coming Up", nil)]];
    SLSourceItem *playlists = [self groupWithTitle:NSLocalizedString(@"PLAYLISTS", nil)];
    self.sourceGroups = [NSMutableArray arrayWithObjects:library, playlists, nil];
    NSArray *open = [[NSUserDefaults standardUserDefaults] arrayForKey:@"SoundLibraryOpenFolders"];
    self.openFolders = [NSMutableSet setWithArray:open ?: @[]];
    [self fillPlaylists];
    [self.sourceList reloadData];
    [self openSourceItems:self.sourceGroups];
}

static SLSourceKind kindOfPlaylist(SLPlaylist *p)
{
    if (p.folder) {
        return SLSourceFolder;
    }
    return [p isSmart] ? SLSourceSmartPlaylist : SLSourcePlaylist;
}

static void collectItems(SLSourceItem *item, NSMutableDictionary *into)
{
    for (SLSourceItem *child in item.children) {
        if (child.playlist) {
            into[@(child.playlist.playlistID)] = child;
        }
        collectItems(child, into);
    }
}

// Folders first, then smart playlists, then the others, each in the
// order made, as the rules lists stand apart from what the user put
// together by hand; the same inside every folder
- (void)fillChildrenOf:(SLSourceItem *)parent folder:(SLPlaylist *)folder
              existing:(NSDictionary *)existing
{
    NSMutableArray *folders = [NSMutableArray array];
    NSMutableArray *smart = [NSMutableArray array];
    NSMutableArray *plain = [NSMutableArray array];
    for (SLPlaylist *p in [[self library] childrenOfPlaylist:folder]) {
        // The same item object for the same playlist, so the selection
        // and the playing source survive a reload
        SLSourceItem *item = existing[@(p.playlistID)];
        if (item == nil || item.playlist != p) {
            item = [self itemWithKind:kindOfPlaylist(p) title:p.name];
            item.playlist = p;
        }
        item.kind = kindOfPlaylist(p);
        item.title = p.name;
        if (p.folder) {
            item.children = item.children ?: [NSMutableArray array];
            [self fillChildrenOf:item folder:p existing:existing];
            [folders addObject:item];
        } else {
            item.children = nil;
            [([p isSmart] ? smart : plain) addObject:item];
        }
    }
    [parent.children setArray:folders];
    [parent.children addObjectsFromArray:smart];
    [parent.children addObjectsFromArray:plain];
}

- (void)fillPlaylists
{
    SLSourceItem *group = self.sourceGroups[1];
    NSMutableDictionary *existing = [NSMutableDictionary dictionary];
    collectItems(group, existing);
    [self fillChildrenOf:group folder:nil existing:existing];
}

- (void)openSourceItems:(NSArray *)items
{
    for (SLSourceItem *item in items) {
        if (item.group || (item.kind == SLSourceFolder
                           && [self.openFolders containsObject:item.playlist.persistentID ?: @""])) {
            [self.sourceList expandItem:item];
            [self openSourceItems:item.children];
        }
    }
}

- (void)reloadSources
{
    SLSourceItem *selected = self.selectedSource;
    [self fillPlaylists];
    [self.sourceList reloadData];
    [self openSourceItems:self.sourceGroups];
    if (selected.playlist && ![[[self library] playlists] containsObject:selected.playlist]) {
        [self selectSourceItem:[self.sourceGroups[0] children][0]];
        return;
    }
    NSInteger row = [self.sourceList rowForItem:selected];
    if (row >= 0 && [self.sourceList selectedRow] != row) {
        [self.sourceList selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
}

static SLSourceItem *findItem(SLSourceItem *item, SLPlaylist *playlist)
{
    for (SLSourceItem *child in item.children) {
        if (child.playlist == playlist) {
            return child;
        }
        SLSourceItem *found = findItem(child, playlist);
        if (found) {
            return found;
        }
    }
    return nil;
}

- (SLSourceItem *)itemForPlaylist:(SLPlaylist *)playlist
{
    // Its folders are opened, so it can be seen
    for (SLPlaylist *f = [[self library] parentOfPlaylist:playlist]; f; f = [[self library] parentOfPlaylist:f]) {
        [self.openFolders addObject:f.persistentID];
    }
    [self reloadSources];
    return findItem(self.sourceGroups[1], playlist);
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
    self.appliedSearch = @"";
    self.showingDuplicates = NO;
    [self restoreViewModeOfSource];
    if (item.kind == SLSourceRadio || item.kind == SLSourcePodcasts) {
        self.sourceTracks = @[];
        self.displayedTracks = @[];
        self.songRows = @[];
        self.albumLayout = nil;
        self.albums = @[];
        [self reloadStreams];
        [self updateView];
        [self layoutContent];
        [self reloadCovers];
        return;
    }
    // A playlist is shown in its own order, what is coming up in the
    // order it plays; the library by artist
    if (item.kind == SLSourcePlaylist || item.kind == SLSourceComingUp) {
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
    [self reloadCovers];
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
    return [item group] || ((SLSourceItem *)item).kind == SLSourceFolder;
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
        SLUndoRegisterPlaylistChange([self library], source.playlist, NSLocalizedString(@"Rename Playlist", nil));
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
    return ![item group];
}

- (void)outlineViewItemDidExpand:(NSNotification *)n
{
    SLSourceItem *item = [n userInfo][@"NSObject"];
    if (item.kind == SLSourceFolder && item.playlist.persistentID
        && ![self.openFolders containsObject:item.playlist.persistentID]) {
        [self.openFolders addObject:item.playlist.persistentID];
        [self saveOpenFolders];
    }
}

- (void)saveOpenFolders
{
    [[NSUserDefaults standardUserDefaults] setObject:[self.openFolders allObjects]
                                              forKey:@"SoundLibraryOpenFolders"];
}

- (void)outlineViewItemDidCollapse:(NSNotification *)n
{
    SLSourceItem *item = [n userInfo][@"NSObject"];
    if (item.kind == SLSourceFolder && item.playlist.persistentID) {
        [self.openFolders removeObject:item.playlist.persistentID];
        [self saveOpenFolders];
    }
}

- (void)outlineView:(NSOutlineView *)outline willDisplayCell:(id)cell
     forTableColumn:(NSTableColumn *)column item:(id)item
{
    SLSourceItem *source = item;
    [cell setFont:source.group ? METRICS_FONT_LABEL_BOLD_10 : METRICS_FONT_SYSTEM_REGULAR_13];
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
        case SLSourceFolder:
            glyph = @"folder";
            break;
        case SLSourceComingUp:
            glyph = @"comingUp";
            break;
        }
    }
    [(SLImageTextCell *)cell setImage:glyph ? [self sourceIcon:glyph] : nil];
    NSUInteger unplayed = !source.group && source.kind == SLSourcePodcasts ? [self.podcastCenter unplayedCount] : 0;
    [(SLImageTextCell *)cell setBadge:unplayed > 0 ? [NSString stringWithFormat:@"%lu", (unsigned long)unplayed] : nil];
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

#pragma mark - Dragging playlists

- (BOOL)outlineView:(NSOutlineView *)outline writeItems:(NSArray *)items toPasteboard:(NSPasteboard *)pboard
{
    NSMutableArray *ids = [NSMutableArray array];
    for (SLSourceItem *item in items) {
        if (item.playlist.persistentID == nil) {
            return NO;
        }
        [ids addObject:item.playlist.persistentID];
    }
    [pboard declareTypes:@[SLPlaylistsPboardType] owner:nil];
    [pboard setPropertyList:ids forType:SLPlaylistsPboardType];
    return YES;
}

- (NSArray *)playlistsFromPasteboard:(NSPasteboard *)pboard
{
    NSMutableArray *playlists = [NSMutableArray array];
    for (id pid in [pboard propertyListForType:SLPlaylistsPboardType]) {
        SLPlaylist *p = [pid isKindOfClass:[NSString class]] ? [[self library] playlistWithPersistentID:pid] : nil;
        if (p) {
            [playlists addObject:p];
        }
    }
    return playlists;
}

#pragma mark - Dropping on sources

- (NSDragOperation)outlineView:(NSOutlineView *)outline validateDrop:(id<NSDraggingInfo>)info
                  proposedItem:(id)item proposedChildIndex:(NSInteger)index
{
    SLSourceItem *target = item;
    NSPasteboard *pboard = [info draggingPasteboard];
    if ([[pboard types] containsObject:SLPlaylistsPboardType]) {
        // Into a folder, or out to the top; never into itself
        SLPlaylist *folder = target.kind == SLSourceFolder && !target.group ? target.playlist : nil;
        if (folder == nil && !(target == nil || target == self.sourceGroups[1])) {
            return NSDragOperationNone;
        }
        for (SLPlaylist *p in [self playlistsFromPasteboard:pboard]) {
            if (p == folder || [[[self library] descendantsOfPlaylist:p] containsObject:folder]) {
                return NSDragOperationNone;
            }
        }
        [outline setDropItem:folder ? target : self.sourceGroups[1] dropChildIndex:NSOutlineViewDropOnItemIndex];
        // The outline view offers no move between its own rows
        return NSDragOperationGeneric;
    }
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
    if ([[pboard types] containsObject:SLPlaylistsPboardType]) {
        SLPlaylist *folder = target.kind == SLSourceFolder && !target.group ? target.playlist : nil;
        NSArray *moving = [self playlistsFromPasteboard:pboard];
        SLUndoRegisterPlaylistMoves([self library], moving);
        [[self library] beginChanges];
        for (SLPlaylist *p in moving) {
            [[self library] movePlaylist:p intoFolder:folder];
        }
        [[self library] endChanges];
        if (folder) {
            [self.openFolders addObject:folder.persistentID];
            [self reloadSources];
        }
        return YES;
    }
    NSArray *tracks = [self tracksFromPasteboard:pboard];
    NSArray *files = [[pboard types] containsObject:NSFilenamesPboardType]
        ? [pboard propertyListForType:NSFilenamesPboardType] : nil;
    SLPlaylist *playlist = target.playlist;
    if (target == nil || target.group) {
        SLLibrary *lib = [self library];
        playlist = [lib addPlaylistNamed:[lib uniquePlaylistName:@"untitled playlist"] smartRules:nil];
        SLUndoRegisterPlaylistCreation(lib, playlist, NSLocalizedString(@"New Playlist", nil));
    } else if ([tracks count] > 0) {
        SLUndoRegisterPlaylistChange([self library], playlist, NSLocalizedString(@"Add to Playlist", nil));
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

#pragma mark - Source list menu

- (NSMenu *)sourceListMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Playlist", nil)];
    NSArray *items = @[@[NSLocalizedString(@"Play", nil), @"playSelectedPlaylist:"], @[NSLocalizedString(@"Rename", nil), @"renamePlaylist:"],
                       @[NSLocalizedString(@"Delete", nil), @"deletePlaylist:"], @[NSLocalizedString(@"Edit Smart Playlist...", nil), @"editSmartPlaylist:"],
                       @[@"-", @""], @[NSLocalizedString(@"New Playlist", nil), @"newPlaylist:"],
                       @[NSLocalizedString(@"New Smart Playlist...", nil), @"newSmartPlaylist:"], @[NSLocalizedString(@"New Folder", nil), @"newPlaylistFolder:"]];
    for (NSArray *spec in items) {
        if ([spec[0] isEqual:@"-"]) {
            [menu addItem:[NSMenuItem separatorItem]];
            continue;
        }
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:spec[0] action:NSSelectorFromString(spec[1])
                                                  keyEquivalent:@""];
        [item setTarget:self];
    }
    return menu;
}

- (IBAction)playSelectedPlaylist:(id)sender
{
    NSArray *tracks = self.displayedTracks;
    if ([self selectedPlaylist] != nil && [tracks count] > 0) {
        [self.playback playTracks:tracks startingAt:tracks[0] source:self.selectedSource];
    }
}

@end

@implementation SLSourceListView

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    id target = [self delegate];
    if ((c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey)
        && [target respondsToSelector:@selector(selectedPlaylist)] && [target selectedPlaylist] != nil) {
        [target deletePlaylist:self];
        return;
    }
    [super keyDown:event];
}

@end
