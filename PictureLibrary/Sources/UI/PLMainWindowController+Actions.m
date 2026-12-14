/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLMainWindowController+Private.h"
#import "PLLibrary.h"
#import "PLLibraryFolder.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLSmartRules.h"
#import "PLFormat.h"
#import "PLThumbnailCache.h"
#import "PLExporter.h"
#import "PLExportPanel.h"
#import "PLSmartAlbumEditor.h"
#import "PLSlideshow.h"
#import "PLSlideshowPanel.h"
#import "PLSlideshowSettings.h"
#import "PLSoundtrackPlayer.h"
#import "PLPreferencesWindow.h"
#import "PLPrompt.h"
#import "AppearanceMetrics.h"

@interface PLMainWindowController (ActionsPrivate) <PLSlideshowDelegate>
@end

@implementation PLMainWindowController (Actions)

#pragma mark - Importing

- (void)importPhotos:(id)sender
{
    if ([self.importer importing]) {
        return;
    }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setTitle:NSLocalizedString(@"Import Photos", nil)];
    [panel setPrompt:NSLocalizedString(@"Import", nil)];
    [panel setCanChooseFiles:YES];
    [panel setCanChooseDirectories:YES];
    [panel setAllowsMultipleSelection:YES];
    // Photos usually come from the home folder, not from where the
    // program was started
    [panel setDirectoryURL:[NSURL fileURLWithPath:NSHomeDirectory()]];
    if ([panel runModal] != NSOKButton) {
        return;
    }
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *url in [panel URLs]) {
        if ([url path]) {
            [paths addObject:[url path]];
        }
    }
    [self importPaths:paths];
}

#pragma mark - Albums

- (NSString *)unusedAlbumName:(NSString *)base
{
    NSMutableSet *taken = [NSMutableSet set];
    for (PLAlbum *a in [self.library allAlbums]) {
        [taken addObject:a.name ?: @""];
    }
    NSString *name = base;
    for (NSUInteger n = 2; [taken containsObject:name]; n++) {
        name = [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n];
    }
    return name;
}

/// The folder new albums go into: the chosen one, or the one the chosen
/// album is in.
- (int64_t)folderForNewAlbum
{
    PLAlbum *a = [self selectedAlbum];
    if (a == nil) {
        return 0;
    }
    return a.kind == PLAlbumKindFolder ? a.albumID : a.parentID;
}

- (void)startRenaming:(PLAlbum *)album
{
    PLSourceItem *item = [self itemForAlbum:album];
    [self selectSourceItem:item];
    NSInteger row = [self.sourceList rowForItem:item];
    if (row >= 0) {
        [self.window makeFirstResponder:self.sourceList];
        [self.sourceList editColumn:0 row:row withEvent:nil select:YES];
    }
}

- (void)newAlbum:(id)sender
{
    PLAlbum *album = [self.library addAlbumNamed:[self unusedAlbumName:NSLocalizedString(@"Untitled Album", nil)] kind:PLAlbumKindAlbum
                                        inFolder:[self folderForNewAlbum]];
    [self startRenaming:album];
}

- (void)newFolder:(id)sender
{
    PLAlbum *folder = [self.library addAlbumNamed:[self unusedAlbumName:NSLocalizedString(@"Untitled Folder", nil)] kind:PLAlbumKindFolder
                                         inFolder:[self folderForNewAlbum]];
    [self.openFolders addObject:@(folder.albumID)];
    [self startRenaming:folder];
}

- (void)newAlbumFromSelection:(id)sender
{
    NSArray *photos = [self targetPhotos];
    if ([photos count] == 0) {
        return;
    }
    NSString *name = PLAskForText(self.window, NSLocalizedString(@"New Album", nil), NSLocalizedString(@"Name of the new album:", nil), nil,
                                  [self unusedAlbumName:NSLocalizedString(@"Untitled Album", nil)], NSLocalizedString(@"Create", nil));
    if ([name length] == 0) {
        return;
    }
    PLAlbum *album = [self.library addAlbumNamed:name kind:PLAlbumKindAlbum inFolder:[self folderForNewAlbum]];
    [self.library addPhotos:photos toAlbum:album];
    [self selectSourceItem:[self itemForAlbum:album]];
}

- (void)newSmartAlbum:(id)sender
{
    NSString *name = [self unusedAlbumName:NSLocalizedString(@"Untitled Smart Album", nil)];
    PLSmartRules *rules = [PLSmartAlbumEditor runWithName:&name rules:nil title:NSLocalizedString(@"New Smart Album", nil)
                                                 keywords:[self.library allKeywords] over:self.window];
    if (rules == nil) {
        return;
    }
    PLAlbum *album = [self.library addAlbumNamed:name kind:PLAlbumKindSmart inFolder:[self folderForNewAlbum]];
    [self.library setRules:rules ofAlbum:album];
    [self selectSourceItem:[self itemForAlbum:album]];
}

- (void)editSmartAlbum:(id)sender
{
    PLAlbum *album = [self selectedAlbum];
    if (album.kind != PLAlbumKindSmart) {
        return;
    }
    NSString *name = album.name;
    PLSmartRules *rules = [PLSmartAlbumEditor runWithName:&name rules:album.rules title:NSLocalizedString(@"Edit Smart Album", nil)
                                                 keywords:[self.library allKeywords] over:self.window];
    if (rules == nil) {
        return;
    }
    if (![name isEqual:album.name]) {
        [self.library renameAlbum:album to:name];
    }
    [self.library setRules:rules ofAlbum:album];
}

- (void)renameAlbum:(id)sender
{
    PLAlbum *album = [self selectedAlbum];
    if (album) {
        [self startRenaming:album];
    }
}

- (void)deleteAlbum:(id)sender
{
    PLAlbum *album = [self selectedAlbum];
    if (album == nil) {
        return;
    }
    NSString *message = album.kind == PLAlbumKindFolder
        ? NSLocalizedString(@"The folder and the albums in it will be deleted. The photos stay in the library.", nil)
        : NSLocalizedString(@"The album will be deleted. The photos stay in the library.", nil);
    NSInteger answer = NSRunAlertPanel([NSString stringWithFormat:NSLocalizedString(@"Delete \"%@\"?", nil), album.name],
                                       @"%@", NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil,
                                       message);
    if (answer != NSAlertDefaultReturn) {
        return;
    }
    [self.library deleteAlbum:album];
}

- (BOOL)addPhotoIDs:(NSArray *)ids toAlbum:(PLAlbum *)album
{
    if (album == nil || album.kind != PLAlbumKindAlbum) {
        return NO;
    }
    NSMutableArray *photos = [NSMutableArray array];
    for (NSNumber *n in ids) {
        PLPhoto *p = [self.library photoWithID:[n longLongValue]];
        if (p && !p.trashed) {
            [photos addObject:p];
        }
    }
    if ([photos count] == 0) {
        return NO;
    }
    [self.library addPhotos:photos toAlbum:album];
    return YES;
}

#pragma mark - Events

- (void)makeKeyPhoto:(id)sender
{
    NSArray *photos = [self targetPhotos];
    if ([photos count] != 1) {
        return;
    }
    PLPhoto *p = photos[0];
    PLEvent *event = [self.library eventWithID:p.eventID];
    if (event) {
        [self.library setKeyPhoto:p ofEvent:event];
    }
}

- (PLEvent *)eventToRename
{
    if (self.openEvent) {
        return self.openEvent;
    }
    NSArray *events = self.state.showsEvents ? [self selectedEvents] : @[];
    return [events count] == 1 ? events[0] : nil;
}

- (void)renameEvent:(id)sender
{
    PLEvent *event = [self eventToRename];
    if (event == nil) {
        return;
    }
    NSString *name = PLAskForText(self.window, NSLocalizedString(@"Rename Event", nil), NSLocalizedString(@"Name of the event:", nil), nil, event.name, NSLocalizedString(@"Rename", nil));
    if ([name length] > 0 && ![name isEqual:event.name]) {
        [self.library renameEvent:event to:name];
    }
}

- (void)mergeEvents:(id)sender
{
    NSArray *events = self.state.showsEvents ? [self selectedEvents] : @[];
    if ([events count] < 2) {
        return;
    }
    [self.library mergeEvents:events];
}

#pragma mark - Photos

- (void)editPhoto:(id)sender
{
    if (self.viewing) {
        return;
    }
    NSArray *chosen = [self selectedPhotos];
    if ([chosen count] == 0 || self.state.showsEvents) {
        return;
    }
    NSUInteger i = [self.shownPhotos indexOfObject:chosen[0]];
    if (i != NSNotFound) {
        [self openViewerWithPhotos:self.shownPhotos index:i];
    }
}

- (void)rotate:(BOOL)clockwise
{
    if (!self.state.rotateEnabled) {
        return;
    }
    for (PLPhoto *p in [self targetPhotos]) {
        PLEdits *edits = [(self.viewing ? (self.workingEdits ?: p.edits) : p.edits) editsByRotatingClockwise:clockwise];
        self.workingEdits = nil;
        [self.library setEdits:edits ofPhoto:p];
        [self.thumbnails forgetPhoto:p];
    }
    if (self.viewing) {
        self.viewer.image = nil;
        [self showViewerPhoto];
    }
}

- (void)rotateLeft:(id)sender
{
    [self rotate:NO];
}

- (void)rotateRight:(id)sender
{
    [self rotate:YES];
}

- (void)revertToOriginal:(id)sender
{
    NSArray *photos = [self targetPhotos];
    if ([photos count] != 1 || self.cropping) {
        return;
    }
    PLPhoto *p = photos[0];
    self.workingEdits = nil;
    [self.library setEdits:[PLEdits edits] ofPhoto:p];
    [self.thumbnails forgetPhoto:p];
    if (self.viewing) {
        self.viewer.image = nil;
        [self showViewerPhoto];
    }
}

- (void)setRatingFromMenu:(id)sender
{
    NSArray *photos = [self targetPhotos];
    if ([photos count] > 0) {
        [self.library setRating:[sender tag] ofPhotos:photos];
    }
}

- (void)toggleInfo:(id)sender
{
    if (self.infoPanel == nil) {
        self.infoPanel = [[PLInfoPanel alloc] initWithLibrary:self.library folder:self.folder];
    }
    if ([self.infoPanel isVisible]) {
        [self.infoPanel close];
        return;
    }
    [self.infoPanel showPhotos:[self targetPhotos]];
    [self.infoPanel orderFront];
}

#pragma mark - Deleting

- (void)delete:(id)sender
{
    if (!self.state.deleteEnabled) {
        return;
    }
    [self deletePhotos:[self targetPhotos]];
}

- (void)deletePhotos:(NSArray *)photos
{
    if ([photos count] == 0) {
        return;
    }
    switch (self.selectedSource.kind) {
    case PLSourceAlbum:
        [self.library removePhotos:photos fromAlbum:[self selectedAlbum]];
        return;
    case PLSourceTrash:
        [self deletePermanently:photos];
        return;
    default:
        break;
    }
    // The thumbnails stay: the Trash shows them, and Put Back needs them
    [self.library moveToTrash:photos];
}

- (void)deletePermanently:(NSArray *)photos
{
    NSUInteger copied = 0;
    for (PLPhoto *p in photos) {
        if (!p.referenced) {
            copied++;
        }
    }
    NSString *message = copied > 0
        ? NSLocalizedString(@"The photos copied into the library are deleted from the disk. This cannot be undone.", nil)
        : NSLocalizedString(@"The photos are taken out of the library; their files stay where they are.", nil);
    NSInteger answer = NSRunAlertPanel([NSString stringWithFormat:NSLocalizedString(@"Delete %@ permanently?", nil),
                                                                  PLPhotoCount([photos count])],
                                       @"%@", NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil, message);
    if (answer != NSAlertDefaultReturn) {
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    for (PLPhoto *p in photos) {
        for (NSString *thumb in [self.folder thumbnailsOfPhotoID:p.photoID]) {
            [fm removeItemAtPath:thumb error:NULL];
        }
        // Only what the library itself holds; files referenced in place
        // belong to the person
        if (!p.referenced) {
            NSString *path = [self.folder fileOfPhoto:p];
            if (path) {
                [fm removeItemAtPath:path error:NULL];
            }
        }
    }
    [self.library removePhotos:photos];
}

- (void)putBack:(id)sender
{
    if (self.selectedSource.kind != PLSourceTrash) {
        return;
    }
    NSArray *photos = [self targetPhotos];
    if ([photos count] > 0) {
        [self.library putBackFromTrash:photos];
    }
}

- (void)emptyTrash:(id)sender
{
    NSArray *photos = [self.library trashedPhotos];
    if ([photos count] > 0) {
        [self deletePermanently:photos];
    }
}

#pragma mark - Export

- (NSArray *)exportTargets
{
    if (self.viewing) {
        return [self targetPhotos];
    }
    return [self selectedPhotos];
}

- (void)exportPhotos:(id)sender
{
    NSArray *photos = [self exportTargets];
    if ([photos count] == 0) {
        return;
    }
    PLExportOptions *options = [PLExportPanel runForCount:[photos count] over:self.window];
    if (options == nil) {
        return;
    }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setTitle:NSLocalizedString(@"Export To", nil)];
    [panel setPrompt:NSLocalizedString(@"Export", nil)];
    [panel setCanChooseFiles:NO];
    [panel setCanChooseDirectories:YES];
    [panel setCanCreateDirectories:YES];
    [panel setAllowsMultipleSelection:NO];
    // The folder exported to last, else the pictures folder rather than
    // wherever the program was started
    NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:PLDefaultsExportFolder];
    if (last == nil) {
        last = [NSHomeDirectory() stringByAppendingPathComponent:@"Pictures"];
    }
    [panel setDirectoryURL:[NSURL fileURLWithPath:last]];
    if ([panel runModal] != NSOKButton) {
        return;
    }
    // With no folder chosen inside it, the folder shown is meant
    NSString *directory = [[[panel URLs] firstObject] path] ?: [[panel directoryURL] path];
    if (directory == nil) {
        return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:directory forKey:PLDefaultsExportFolder];
    __weak PLMainWindowController *weakSelf = self;
    self.progressText = [NSString stringWithFormat:NSLocalizedString(@"Exporting %@...", nil), PLPhotoCount([photos count])];
    [self updateView];
    [self.exporter exportPhotos:photos toDirectory:directory options:options
        progress:^(NSUInteger done, NSUInteger total) {
            PLMainWindowController *me = weakSelf;
            me.progressText = [NSString stringWithFormat:NSLocalizedString(@"Exporting %@ of %@...", nil),
                                                         PLGroupedNumber(MIN(done + 1, total)),
                                                         PLGroupedNumber(total)];
            [me updateView];
        }
        completion:^(NSUInteger written, NSArray *failed) {
            PLMainWindowController *me = weakSelf;
            me.progressText = nil;
            [me updateView];
            if ([failed count] > 0) {
                NSRunAlertPanel(NSLocalizedString(@"Some photos were not exported", nil),
                                NSLocalizedString(@"%@ exported. These could not be: %@", nil), @"OK", nil, nil,
                                PLPhotoCount(written), [failed componentsJoinedByString:@", "]);
            }
        }];
}

#pragma mark - Slideshow

- (void)startSlideshow:(id)sender
{
    if (!self.state.slideshowEnabled || self.slideshow) {
        return;
    }
    // The photos chosen, else all shown, from the one shown large
    NSArray *photos = self.viewing ? self.viewerPhotos : [self selectedPhotos];
    NSUInteger start = self.viewing ? self.viewerIndex : 0;
    if ([photos count] < 2 && !self.viewing) {
        photos = self.state.showsEvents ? [self.library photos] : self.shownPhotos;
        start = 0;
    }
    if ([photos count] == 0) {
        return;
    }
    NSArray *songs = nil;
    PLSlideshowSettings *settings = [PLSlideshowPanel runForCount:[photos count] over:self.window songs:&songs];
    if (settings == nil) {
        return;
    }
    // nil when there is no music, or none of it can be found
    PLSoundtrackPlayer *soundtrack = [songs count] > 0 ? [[PLSoundtrackPlayer alloc] initWithSongs:songs] : nil;
    self.slideshow = [[PLSlideshow alloc] initWithPhotos:photos start:start thumbnails:self.thumbnails
                                                settings:settings soundtrack:soundtrack];
    self.slideshow.delegate = self;
    [self.infoPanel close];
    [self.adjustPanel close];
    [self.slideshow start];
}

- (void)slideshowDidEnd:(PLSlideshow *)slideshow atPhoto:(PLPhoto *)photo
{
    self.slideshow = nil;
    [self.window makeKeyAndOrderFront:nil];
    if (self.viewing && photo) {
        NSUInteger i = [self.viewerPhotos indexOfObject:photo];
        if (i != NSNotFound && i != self.viewerIndex) {
            self.viewerIndex = i;
            self.viewer.image = nil;
            [self updateView];
            [self showViewerPhoto];
        }
    }
}

#pragma mark - View

- (void)focusSearch:(id)sender
{
    [self.window makeFirstResponder:self.searchField];
}

- (void)zoomIn:(id)sender
{
    [self.sizeSlider setDoubleValue:MIN(METRICS_THUMBNAIL_MAX_SIDE, [self.sizeSlider doubleValue] + 32)];
    [self.sizeSlider sendAction:[self.sizeSlider action] to:[self.sizeSlider target]];
}

- (void)zoomOut:(id)sender
{
    [self.sizeSlider setDoubleValue:MAX(METRICS_THUMBNAIL_MIN_SIDE, [self.sizeSlider doubleValue] - 32)];
    [self.sizeSlider sendAction:[self.sizeSlider action] to:[self.sizeSlider target]];
}

- (void)toggleTitles:(id)sender
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:![d boolForKey:PLDefaultsShowTitles] forKey:PLDefaultsShowTitles];
    [[NSNotificationCenter defaultCenter] postNotificationName:PLPreferencesDidChangeNotification object:nil];
}

- (void)toggleRatings:(id)sender
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:![d boolForKey:PLDefaultsShowRatings] forKey:PLDefaultsShowRatings];
    [[NSNotificationCenter defaultCenter] postNotificationName:PLPreferencesDidChangeNotification object:nil];
}

- (void)showEvents:(id)sender
{
    [self selectSourceKind:PLSourceEvents];
}

- (void)showAllPhotos:(id)sender
{
    [self selectSourceKind:PLSourcePhotos];
}

- (void)toggleToolbarShown:(id)sender
{
    [self.window toggleToolbarShown:sender];
}

#pragma mark - Validation

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL a = [item action];
    PLViewState *s = self.state;
    PLAlbum *album = [self selectedAlbum];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (a == @selector(importPhotos:)) {
        return ![self.importer importing];
    }
    if (a == @selector(newAlbum:) || a == @selector(newFolder:) || a == @selector(newSmartAlbum:)) {
        return !self.cropping;
    }
    if (a == @selector(newAlbumFromSelection:)) {
        return s.newAlbumFromSelectionEnabled;
    }
    if (a == @selector(editSmartAlbum:)) {
        return album.kind == PLAlbumKindSmart && album != nil;
    }
    if (a == @selector(renameAlbum:) || a == @selector(deleteAlbum:)) {
        return album != nil;
    }
    if (a == @selector(makeKeyPhoto:)) {
        return !self.state.showsEvents && [[self targetPhotos] count] == 1
            && self.selectedSource.kind != PLSourceTrash;
    }
    if (a == @selector(renameEvent:)) {
        return [self eventToRename] != nil && !self.viewing;
    }
    if (a == @selector(mergeEvents:)) {
        return s.showsEvents && [[self selectedEvents] count] > 1;
    }
    if (a == @selector(editPhoto:)) {
        return s.editEnabled && !self.viewing;
    }
    if (a == @selector(rotateLeft:) || a == @selector(rotateRight:)) {
        return s.rotateEnabled;
    }
    if (a == @selector(cropPhoto:) || a == @selector(toggleAdjust:)) {
        return s.editToolsEnabled || (!self.viewing && s.editEnabled);
    }
    if (a == @selector(revertToOriginal:)) {
        return s.revertEnabled && !self.cropping;
    }
    if (a == @selector(setRatingFromMenu:)) {
        NSArray *photos = [self targetPhotos];
        BOOL all = [photos count] > 0;
        for (PLPhoto *p in photos) {
            all = all && p.rating == [item tag];
        }
        [item setState:all ? NSOnState : NSOffState];
        return s.ratingEnabled;
    }
    if (a == @selector(delete:)) {
        [item setTitle:s.deleteTitle ?: NSLocalizedString(@"Move to Trash", nil)];
        return s.deleteEnabled;
    }
    if (a == @selector(putBack:)) {
        return s.putBackEnabled;
    }
    if (a == @selector(emptyTrash:)) {
        return [[self.library trashedPhotos] count] > 0;
    }
    if (a == @selector(exportPhotos:)) {
        return s.exportEnabled;
    }
    if (a == @selector(startSlideshow:)) {
        return s.slideshowEnabled;
    }
    if (a == @selector(showPreviousPhoto:)) {
        return self.viewing && s.previousEnabled;
    }
    if (a == @selector(showNextPhoto:)) {
        return self.viewing && s.nextEnabled;
    }
    if (a == @selector(closeEvent:)) {
        return self.openEvent != nil && !self.viewing;
    }
    if (a == @selector(closeViewerClicked:)) {
        return self.viewing && !self.cropping;
    }
    if (a == @selector(zoomIn:) || a == @selector(zoomOut:)) {
        return s.sizeSliderEnabled;
    }
    if (a == @selector(toggleTitles:)) {
        [item setState:[d boolForKey:PLDefaultsShowTitles] ? NSOnState : NSOffState];
        return YES;
    }
    if (a == @selector(toggleRatings:)) {
        [item setState:[d boolForKey:PLDefaultsShowRatings] ? NSOnState : NSOffState];
        return YES;
    }
    if (a == @selector(toggleInfo:)) {
        [item setTitle:[self.infoPanel isVisible] ? NSLocalizedString(@"Hide Info", nil) : NSLocalizedString(@"Show Info", nil)];
        return YES;
    }
    if (a == @selector(toggleToolbarShown:)) {
        [item setTitle:[[self.window toolbar] isVisible] ? NSLocalizedString(@"Hide Toolbar", nil) : NSLocalizedString(@"Show Toolbar", nil)];
        return YES;
    }
    if (a == @selector(focusSearch:)) {
        return s.searchEnabled;
    }
    return YES;
}

@end
