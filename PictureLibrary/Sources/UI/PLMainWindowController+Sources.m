/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLMainWindowController+Private.h"
#import "PLLibrary.h"
#import "PLPhoto.h"
#import "PLCameraCard.h"
#import "PLGlyphs.h"
#import "PLImageTextCell.h"
#import "AppearanceMetrics.h"

static NSString *const kOpenFoldersKey = @"PictureLibraryOpenFolders";

@implementation PLMainWindowController (Sources)

- (PLSourceItem *)itemWithKind:(PLSourceKind)kind title:(NSString *)title
{
    PLSourceItem *item = [[PLSourceItem alloc] init];
    item.kind = kind;
    item.title = title;
    return item;
}

- (PLSourceItem *)groupWithTitle:(NSString *)title
{
    PLSourceItem *group = [[PLSourceItem alloc] init];
    group.group = YES;
    group.title = title;
    group.children = [NSMutableArray array];
    return group;
}

- (PLSourceItem *)albumsGroup
{
    return self.sourceItems[2];
}

- (void)buildSourceList
{
    PLSourceItem *library = [self groupWithTitle:NSLocalizedString(@"LIBRARY", nil)];
    [library.children addObject:[self itemWithKind:PLSourceEvents title:NSLocalizedString(@"Events", nil)]];
    [library.children addObject:[self itemWithKind:PLSourcePhotos title:NSLocalizedString(@"Photos", nil)]];
    [library.children addObject:[self itemWithKind:PLSourceTrash title:NSLocalizedString(@"Trash", nil)]];
    PLSourceItem *recent = [self groupWithTitle:NSLocalizedString(@"RECENT", nil)];
    [recent.children addObject:[self itemWithKind:PLSourceLastImport title:NSLocalizedString(@"Last Import", nil)]];
    [recent.children addObject:[self itemWithKind:PLSourceLastMonths title:NSLocalizedString(@"Last 12 Months", nil)]];
    PLSourceItem *albums = [self groupWithTitle:NSLocalizedString(@"ALBUMS", nil)];
    self.sourceItems = [NSMutableArray arrayWithObjects:library, recent, albums, nil];
    self.devicesGroup = [self groupWithTitle:NSLocalizedString(@"DEVICES", nil)];
    NSArray *open = [[NSUserDefaults standardUserDefaults] arrayForKey:kOpenFoldersKey];
    self.openFolders = [NSMutableSet setWithArray:open ?: @[]];
    [self fillAlbums];
    [self.sourceList reloadData];
    [self openSourceItems:self.sourceItems];
}

static PLSourceKind kindOfAlbum(PLAlbum *a)
{
    switch (a.kind) {
    case PLAlbumKindFolder:
        return PLSourceFolder;
    case PLAlbumKindSmart:
        return PLSourceSmartAlbum;
    case PLAlbumKindAlbum:
        break;
    }
    return PLSourceAlbum;
}

static void collectItems(PLSourceItem *item, NSMutableDictionary *into)
{
    for (PLSourceItem *child in item.children) {
        if (child.album) {
            into[@(child.album.albumID)] = child;
        }
        collectItems(child, into);
    }
}

- (void)fillChildrenOf:(PLSourceItem *)parent folderID:(int64_t)folderID existing:(NSDictionary *)existing
{
    NSMutableArray *children = [NSMutableArray array];
    for (PLAlbum *a in [self.library albumsInFolder:folderID]) {
        // The same item for the same album, so the selection survives
        PLSourceItem *item = existing[@(a.albumID)];
        if (item == nil) {
            item = [self itemWithKind:kindOfAlbum(a) title:a.name];
        }
        item.album = a;
        item.kind = kindOfAlbum(a);
        item.title = a.name;
        if (a.kind == PLAlbumKindFolder) {
            item.children = item.children ?: [NSMutableArray array];
            [self fillChildrenOf:item folderID:a.albumID existing:existing];
        } else {
            item.children = nil;
        }
        [children addObject:item];
    }
    [parent.children setArray:children];
}

- (void)fillAlbums
{
    NSMutableDictionary *existing = [NSMutableDictionary dictionary];
    collectItems([self albumsGroup], existing);
    [self fillChildrenOf:[self albumsGroup] folderID:0 existing:existing];
}

- (void)reloadDevices:(NSArray *)cards
{
    PLSourceItem *devices = self.devicesGroup;
    NSMutableArray *children = [NSMutableArray array];
    NSArray *titles = [PLCardDetector titlesForCards:cards];
    for (PLCameraCard *card in cards) {
        // The same item for the same card, so the selection survives
        PLSourceItem *item = nil;
        for (PLSourceItem *old in devices.children) {
            if ([old.card isEqual:card]) {
                item = old;
                break;
            }
        }
        if (item == nil) {
            item = [self itemWithKind:PLSourceDevice title:card.name];
            item.card = card;
        }
        // A card of the same name coming or going changes the others' titles
        item.title = titles[[children count]];
        [children addObject:item];
    }
    [devices.children setArray:children];
    // The heading shows only while there is a card under it
    BOOL shown = [self.sourceItems containsObject:devices];
    if ([children count] > 0 && !shown) {
        [self.sourceItems addObject:devices];
    } else if ([children count] == 0 && shown) {
        [self.sourceItems removeObject:devices];
    }
    PLSourceItem *selected = self.selectedSource;
    BOOL selectedGone = selected.kind == PLSourceDevice && ![children containsObject:selected];
    [self.sourceList reloadData];
    [self openSourceItems:self.sourceItems];
    if (selectedGone) {
        // The card shown was taken out
        [self selectSourceKind:PLSourceEvents];
        return;
    }
    if (selected.kind == PLSourceDevice) {
        self.cardPane.title = selected.title;
    }
    NSInteger row = [self.sourceList rowForItem:selected];
    if (row >= 0 && [self.sourceList selectedRow] != row) {
        [self.sourceList selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
}

- (NSSet *)knownPhotoKeys
{
    NSMutableSet *known = [NSMutableSet set];
    for (PLPhoto *p in [self.library allPhotos]) {
        [known addObject:[p duplicateKey]];
    }
    return known;
}

- (void)openSourceItems:(NSArray *)items
{
    for (PLSourceItem *item in items) {
        if (item.group || (item.kind == PLSourceFolder
                           && [self.openFolders containsObject:@(item.album.albumID)])) {
            [self.sourceList expandItem:item];
            [self openSourceItems:item.children];
        }
    }
}

- (void)reloadSources
{
    PLSourceItem *selected = self.selectedSource;
    [self fillAlbums];
    [self.sourceList reloadData];
    [self openSourceItems:self.sourceItems];
    if (selected.album && [self.library albumWithID:selected.album.albumID] == nil) {
        // The album was deleted
        [self selectSourceItem:[self.sourceItems[0] children][0]];
        return;
    }
    NSInteger row = [self.sourceList rowForItem:selected];
    if (row >= 0 && [self.sourceList selectedRow] != row) {
        [self.sourceList selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
}

static PLSourceItem *findItem(PLSourceItem *item, int64_t albumID)
{
    for (PLSourceItem *child in item.children) {
        if (child.album.albumID == albumID) {
            return child;
        }
        PLSourceItem *found = findItem(child, albumID);
        if (found) {
            return found;
        }
    }
    return nil;
}

- (PLSourceItem *)itemForAlbum:(PLAlbum *)album
{
    // Its folders are opened, so it can be seen
    for (PLAlbum *f = [self.library albumWithID:album.parentID]; f; f = [self.library albumWithID:f.parentID]) {
        [self.openFolders addObject:@(f.albumID)];
    }
    [self reloadSources];
    return findItem([self albumsGroup], album.albumID);
}

- (void)selectSourceKind:(PLSourceKind)kind
{
    for (PLSourceItem *top in self.sourceItems) {
        if (!top.group && top.kind == kind) {
            [self selectSourceItem:top];
            return;
        }
        for (PLSourceItem *item in top.children) {
            if (item.kind == kind && item.album == nil) {
                [self selectSourceItem:item];
                return;
            }
        }
    }
}

- (void)selectSourceItem:(PLSourceItem *)item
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
    if (self.viewing) {
        [self closeViewer];
    }
    // Each source starts unsearched and with no event open
    [self.searchField setStringValue:@""];
    self.appliedSearch = @"";
    self.openEvent = nil;
    [self.grid selectIndexes:[NSIndexSet indexSet]];
    if (item.kind == PLSourceDevice) {
        self.cardPane.ejectEnabled = [self canEjectCard:item.card];
        [self.cardPane showCard:item.card known:[self knownPhotoKeys]];
        self.cardPane.title = item.title;
    }
    [self reloadPhotos];
    [self layoutContent];
    [self.grid scrollItemToVisible:0];
    // The newest photos are at the end of a library sorted by date
    if (item.kind == PLSourcePhotos || item.kind == PLSourceEvents) {
        NSUInteger count = [self numberOfItemsInGridView:self.grid];
        if (count > 0) {
            [self.grid scrollItemToVisible:count - 1];
        }
    }
}

- (NSMenu *)sourceListMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Sources", nil)];
    [menu addItemWithTitle:NSLocalizedString(@"New Album", nil) action:@selector(newAlbum:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"New Smart Album...", nil) action:@selector(newSmartAlbum:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"New Folder", nil) action:@selector(newFolder:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:NSLocalizedString(@"Rename", nil) action:@selector(renameAlbum:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Edit Smart Album...", nil) action:@selector(editSmartAlbum:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Delete Album", nil) action:@selector(deleteAlbum:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:NSLocalizedString(@"Empty Trash...", nil) action:@selector(emptyTrash:) keyEquivalent:@""];
    return menu;
}

- (void)sourceClicked:(id)sender
{
    // The row clicked may already count as chosen to the list (a card
    // that took the row of one taken out), so no change is announced; what
    // is shown follows the item clicked, not the row
    NSInteger row = [self.sourceList clickedRow];
    PLSourceItem *item = row >= 0 ? [self.sourceList itemAtRow:row] : nil;
    if (item && !item.group && item != self.selectedSource) {
        [self selectSourceItem:item];
    }
}

- (void)sourceDoubleClicked:(id)sender
{
    PLSourceItem *item = [self.sourceList itemAtRow:[self.sourceList clickedRow]];
    if (item.kind == PLSourceSmartAlbum && item.album) {
        [NSApp sendAction:@selector(editSmartAlbum:) to:self from:sender];
    } else if (item.album) {
        [self.sourceList editColumn:0 row:[self.sourceList clickedRow] withEvent:nil select:YES];
    }
}

#pragma mark - NSOutlineViewDataSource

- (NSInteger)outlineView:(NSOutlineView *)outline numberOfChildrenOfItem:(id)item
{
    return item == nil ? (NSInteger)[self.sourceItems count] : (NSInteger)[[item children] count];
}

- (id)outlineView:(NSOutlineView *)outline child:(NSInteger)index ofItem:(id)item
{
    return item == nil ? self.sourceItems[index] : [item children][index];
}

- (BOOL)outlineView:(NSOutlineView *)outline isItemExpandable:(id)item
{
    return [item group] || ((PLSourceItem *)item).kind == PLSourceFolder;
}

- (id)outlineView:(NSOutlineView *)outline objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
    PLSourceItem *source = item;
    if (source.kind == PLSourceTrash && !source.group) {
        NSUInteger count = [[self.library trashedPhotos] count];
        return count > 0 ? [NSString stringWithFormat:NSLocalizedString(@"Trash (%lu)", nil), (unsigned long)count] : NSLocalizedString(@"Trash", nil);
    }
    return source.title;
}

- (void)outlineView:(NSOutlineView *)outline setObjectValue:(id)value forTableColumn:(NSTableColumn *)column
             byItem:(id)item
{
    PLSourceItem *source = item;
    NSString *name = [[value description] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (source.album && [name length] > 0 && ![name isEqual:source.album.name]) {
        [self.library renameAlbum:source.album to:name];
    }
}

#pragma mark - NSOutlineViewDelegate

- (BOOL)outlineView:(NSOutlineView *)outline shouldEditTableColumn:(NSTableColumn *)column item:(id)item
{
    return [item album] != nil;
}

- (BOOL)outlineView:(NSOutlineView *)outline shouldSelectItem:(id)item
{
    return ![item group];
}

- (BOOL)outlineView:(NSOutlineView *)outline shouldCollapseItem:(id)item
{
    return ![item group];
}

- (void)outlineViewSelectionDidChange:(NSNotification *)n
{
    NSInteger row = [self.sourceList selectedRow];
    if (row >= 0) {
        [self selectSourceItem:[self.sourceList itemAtRow:row]];
    }
}

- (void)saveOpenFolders
{
    [[NSUserDefaults standardUserDefaults] setObject:[self.openFolders allObjects] forKey:kOpenFoldersKey];
}

- (void)outlineViewItemDidExpand:(NSNotification *)n
{
    PLSourceItem *item = [n userInfo][@"NSObject"];
    if (item.kind == PLSourceFolder && item.album && ![self.openFolders containsObject:@(item.album.albumID)]) {
        [self.openFolders addObject:@(item.album.albumID)];
        [self saveOpenFolders];
    }
}

- (void)outlineViewItemDidCollapse:(NSNotification *)n
{
    PLSourceItem *item = [n userInfo][@"NSObject"];
    if (item.kind == PLSourceFolder && item.album) {
        [self.openFolders removeObject:@(item.album.albumID)];
        [self saveOpenFolders];
    }
}

- (NSImage *)sourceIcon:(NSString *)glyph
{
    static NSMutableDictionary *icons;
    if (icons == nil) {
        icons = [NSMutableDictionary dictionary];
    }
    NSImage *image = icons[glyph];
    if (image == nil) {
        image = [PLGlyphs imageNamed:glyph size:16
                               color:[NSColor colorWithCalibratedRed:0.25 green:0.33 blue:0.45 alpha:1]];
        icons[glyph] = image;
    }
    return image;
}

- (void)outlineView:(NSOutlineView *)outline willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column
               item:(id)item
{
    PLSourceItem *source = item;
    [cell setFont:source.group ? METRICS_FONT_LABEL_BOLD_10 : METRICS_FONT_SYSTEM_REGULAR_13];
    [cell setTextColor:source.group ? [NSColor colorWithCalibratedWhite:0.4 alpha:1] : [NSColor blackColor]];
    if (![cell isKindOfClass:[PLImageTextCell class]]) {
        return;
    }
    NSString *glyph = nil;
    if (!source.group) {
        switch (source.kind) {
        case PLSourceEvents:
            glyph = @"events";
            break;
        case PLSourcePhotos:
            glyph = @"photos";
            break;
        case PLSourceLastImport:
            glyph = @"lastImport";
            break;
        case PLSourceLastMonths:
            glyph = @"recent";
            break;
        case PLSourceAlbum:
            glyph = @"album";
            break;
        case PLSourceSmartAlbum:
            glyph = @"smart";
            break;
        case PLSourceFolder:
            glyph = @"folder";
            break;
        case PLSourceTrash:
            glyph = @"trash";
            break;
        case PLSourceDevice:
            glyph = @"card";
            break;
        }
    }
    [(PLImageTextCell *)cell setImage:glyph ? [self sourceIcon:glyph] : nil];
}

#pragma mark - Dropping on sources

- (NSArray *)photoIDsFromPasteboard:(NSPasteboard *)pboard
{
    id list = [pboard propertyListForType:PLPhotoIDsPboardType];
    return [list isKindOfClass:[NSArray class]] ? list : @[];
}

- (NSDragOperation)outlineView:(NSOutlineView *)outline validateDrop:(id<NSDraggingInfo>)info
                  proposedItem:(id)item proposedChildIndex:(NSInteger)index
{
    PLSourceItem *target = item;
    NSPasteboard *pboard = [info draggingPasteboard];
    BOOL photos = [[pboard types] containsObject:PLPhotoIDsPboardType];
    BOOL files = !photos && [[pboard types] containsObject:NSFilenamesPboardType];
    if (photos && target && !target.group && target.kind == PLSourceAlbum) {
        [outline setDropItem:target dropChildIndex:NSOutlineViewDropOnItemIndex];
        return NSDragOperationCopy;
    }
    if (photos && target && !target.group && target.kind == PLSourceTrash
        && self.selectedSource.kind != PLSourceTrash) {
        [outline setDropItem:target dropChildIndex:NSOutlineViewDropOnItemIndex];
        return NSDragOperationMove;
    }
    if (photos && (target == nil || target == [self albumsGroup])) {
        // Below the albums: a new album with them
        [outline setDropItem:[self albumsGroup] dropChildIndex:NSOutlineViewDropOnItemIndex];
        return NSDragOperationCopy;
    }
    if (files && target && !target.group && target.kind != PLSourceTrash && target.kind != PLSourceFolder
        && target.kind != PLSourceSmartAlbum && target.kind != PLSourceDevice) {
        [outline setDropItem:target dropChildIndex:NSOutlineViewDropOnItemIndex];
        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}

- (BOOL)outlineView:(NSOutlineView *)outline acceptDrop:(id<NSDraggingInfo>)info item:(id)item
         childIndex:(NSInteger)index
{
    PLSourceItem *target = item;
    NSPasteboard *pboard = [info draggingPasteboard];
    if ([[pboard types] containsObject:PLPhotoIDsPboardType]) {
        NSArray *ids = [self photoIDsFromPasteboard:pboard];
        if (target.kind == PLSourceTrash && !target.group) {
            NSMutableArray *photos = [NSMutableArray array];
            for (NSNumber *n in ids) {
                PLPhoto *p = [self.library photoWithID:[n longLongValue]];
                if (p) {
                    [photos addObject:p];
                }
            }
            [self.library moveToTrash:photos];
            return YES;
        }
        if (target == [self albumsGroup]) {
            PLAlbum *album = [self.library addAlbumNamed:NSLocalizedString(@"Untitled Album", nil) kind:PLAlbumKindAlbum inFolder:0];
            [self addPhotoIDs:ids toAlbum:album];
            [self selectSourceItem:[self itemForAlbum:album]];
            return YES;
        }
        return [self addPhotoIDs:ids toAlbum:target.album];
    }
    NSArray *files = [pboard propertyListForType:NSFilenamesPboardType];
    if (![files isKindOfClass:[NSArray class]]) {
        return NO;
    }
    return [self importPaths:files];
}

@end
