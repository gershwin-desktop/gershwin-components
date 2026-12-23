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
#import "PLFormat.h"
#import "PLThumbnailCache.h"
#import "PLExporter.h"
#import "PLSlideshow.h"
#import "PLPreferencesWindow.h"
#import "PLBars.h"
#import "PLGlyphs.h"
#import "PLLayout.h"
#import "PLImageTextCell.h"
#import "PLCameraCard.h"
#import "PLCardImport.h"
#import "PLCardWatcher.h"
#import "PLMainThread.h"
#import "AppearanceMetrics.h"

static const CGFloat kSourceWidth = 190.0;
static const CGFloat kWindowMinWidth = 640.0;
static const CGFloat kWindowMinHeight = 420.0;

@implementation PLSourceItem
@end

@implementation PLSourceListView

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    if (c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) {
        [NSApp sendAction:@selector(deleteAlbum:) to:nil from:self];
        return;
    }
    [super keyDown:event];
}

@end

@implementation PLFlippedView

- (BOOL)isFlipped
{
    return YES;
}

@end

/// The grid's own background, also behind the empty message.
static NSColor *gridColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.97 alpha:1];
}

@implementation PLMainWindowController

- (instancetype)initWithLibrary:(PLLibrary *)library folder:(PLLibraryFolder *)folder
                     thumbnails:(PLThumbnailCache *)thumbnails
{
    self = [super init];
    if (self) {
        _library = library;
        _folder = folder;
        _thumbnails = thumbnails;
        _importer = [[PLImporter alloc] initWithFolder:folder];
        [_importer setDelegate:self];
        _exporter = [[PLExporter alloc] initWithFolder:folder];
        _sourcePhotos = @[];
        _shownPhotos = @[];
        _shownEvents = @[];
        _viewerPhotos = @[];
        _appliedSearch = @"";
        _eventPhotos = [NSMutableDictionary dictionary];
        _itemOfPhotoID = [NSMutableDictionary dictionary];
        [self buildWindow];
        [self buildSourceList];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(libraryDidChange:) name:PLLibraryDidChangeNotification
                 object:library];
        [nc addObserver:self selector:@selector(thumbnailDidLoad:) name:PLThumbnailDidLoadNotification
                 object:thumbnails];
        [nc addObserver:self selector:@selector(preferencesChanged:) name:PLPreferencesDidChangeNotification
                 object:nil];
        NSString *searchPath = [[NSProcessInfo processInfo] environment][@"PATH"];
        _ejectTool = [PLCardDetector ejectToolInSearchPath:[searchPath length] > 0 ? searchPath : @"/usr/bin:/bin"];
        _cardWatcher = [[PLCardWatcher alloc] init];
        [nc addObserver:self selector:@selector(cardsChanged:) name:PLCardsDidChangeNotification object:_cardWatcher];
        [self selectSourceKind:PLSourceEvents];
        [_cardWatcher start];
    }
    return self;
}

- (void)dealloc
{
    [_cardWatcher stop];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)showWindow
{
    [_window makeKeyAndOrderFront:nil];
    [_window makeFirstResponder:_grid];
}

#pragma mark - Building

- (void)buildWindow
{
    NSRect frame = NSMakeRect(80, 80, 1040, 680);
    _window = [[NSWindow alloc] initWithContentRect:frame
                                          styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                    | NSMiniaturizableWindowMask | NSResizableWindowMask
                                            backing:NSBackingStoreBuffered defer:NO];
    [_window setTitle:@"PictureLibrary"];
    [_window setMinSize:NSMakeSize(kWindowMinWidth, kWindowMinHeight)];
    [_window setDelegate:self];
    [_window setReleasedWhenClosed:NO];
    [_window setFrameAutosaveName:@"PictureLibraryMainWindow"];
    // Skimming events follows the pointer without a button held
    [_window setAcceptsMouseMovedEvents:YES];

    [self buildToolbarControls];
    [_window setToolbar:[self makeToolbar]];
    NSView *content = [_window contentView];
    NSRect b = [content bounds];
    [self buildBottomBarIn:content];

    _splitView = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, PLBarHeight, NSWidth(b),
                                                               NSHeight(b) - PLBarHeight)];
    [_splitView setVertical:YES];
    [_splitView setDelegate:self];
    [_splitView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [content addSubview:_splitView];

    CGFloat height = NSHeight([_splitView bounds]);
    _sourcePane = [[PLFlippedView alloc] initWithFrame:NSMakeRect(0, 0, kSourceWidth, height)];
    _contentPane = [[PLFlippedView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(b) - kSourceWidth - 1, height)];
    [_splitView addSubview:_sourcePane];
    [_splitView addSubview:_contentPane];
    [_contentPane setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(paneFrameChanged:)
                                                 name:NSViewFrameDidChangeNotification object:_contentPane];
    [_sourcePane setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sourcePaneFrameChanged:)
                                                 name:NSViewFrameDidChangeNotification object:_sourcePane];

    [self buildSourceViews];
    [self buildEventBar];
    [self buildGrid];
    _cardPane = [[PLCardImportPane alloc] initWithThumbnails:_thumbnails];
    _cardPane.delegate = self;
    _cardPane.thumbnailSize = [_sizeSlider doubleValue];
    [[_cardPane view] setHidden:YES];
    [_contentPane addSubview:[_cardPane view]];
    [self buildViewerIn:_contentPane];
    [self layoutContent];
}

- (void)buildBottomBarIn:(NSView *)content
{
    NSRect b = [content bounds];
    _bottomBar = [[PLBarView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(b), PLBarHeight)];
    _bottomBar.hairlineAtTop = YES;
    [_bottomBar setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [content addSubview:_bottomBar];

    _addButton = PLMakeBarButton(@"plus", self, @selector(newAlbum:), NSLocalizedString(@"New album", nil));
    _infoButton = PLMakeBarButton(@"info", self, @selector(toggleInfo:), NSLocalizedString(@"Show or hide the Info panel", nil));
    _slideshowButton = PLMakeBarButton(@"slideshow", self, @selector(startSlideshow:), NSLocalizedString(@"Play a slideshow", nil));
    PLPlaceInBar(@[_addButton, _infoButton, _slideshowButton], _bottomBar, METRICS_SPACE_8);

    CGFloat side = METRICS_BEVEL_ICON_SIDE;
    CGFloat right = NSWidth(b) - METRICS_SPACE_16;
    CGFloat y = floor((PLBarHeight - side) / 2);
    _largeIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(right - side, y, side, side)];
    [_largeIcon setImage:[PLGlyphs imageNamed:@"photoLarge" size:side color:nil]];
    [_largeIcon setAutoresizingMask:NSViewMinXMargin];
    right -= side + METRICS_SPACE_8;
    _sizeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(right - METRICS_BAR_SLIDER_WIDTH,
                                                             floor((PLBarHeight - METRICS_SLIDER_HEIGHT) / 2),
                                                             METRICS_BAR_SLIDER_WIDTH, METRICS_SLIDER_HEIGHT)];
    [[_sizeSlider cell] setControlSize:NSSmallControlSize];
    [_sizeSlider setMinValue:METRICS_THUMBNAIL_MIN_SIDE];
    [_sizeSlider setMaxValue:METRICS_THUMBNAIL_MAX_SIDE];
    double saved = [[NSUserDefaults standardUserDefaults] doubleForKey:PLDefaultsThumbnailSize];
    [_sizeSlider setDoubleValue:saved > 0 ? saved : METRICS_THUMBNAIL_DEFAULT_SIDE];
    [_sizeSlider setContinuous:YES];
    [_sizeSlider setTarget:self];
    [_sizeSlider setAction:@selector(sizeChanged:)];
    [_sizeSlider setToolTip:NSLocalizedString(@"Size of the photos", nil)];
    [_sizeSlider setAutoresizingMask:NSViewMinXMargin];
    right -= METRICS_BAR_SLIDER_WIDTH + METRICS_SPACE_8;
    _smallIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(right - side, y, side, side)];
    [_smallIcon setImage:[PLGlyphs imageNamed:@"photoSmall" size:side color:nil]];
    [_smallIcon setAutoresizingMask:NSViewMinXMargin];
    [_bottomBar addSubview:_smallIcon];
    [_bottomBar addSubview:_sizeSlider];
    [_bottomBar addSubview:_largeIcon];

    CGFloat left = NSMaxX([_slideshowButton frame]) + METRICS_SPACE_16;
    CGFloat labelRight = NSMinX([_smallIcon frame]) - METRICS_SPACE_16;
    _statusLabel = PLMakeLabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [_statusLabel setAlignment:NSCenterTextAlignment];
    [[_statusLabel cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [_statusLabel setFrame:NSMakeRect(left, floor((PLBarHeight - METRICS_SMALL_ROW_HEIGHT) / 2),
                                      labelRight - left, METRICS_SMALL_ROW_HEIGHT)];
    [_statusLabel setAutoresizingMask:NSViewWidthSizable];
    [_bottomBar addSubview:_statusLabel];
}

- (void)buildSourceViews
{
    _sourceList = [[PLSourceListView alloc] initWithFrame:NSMakeRect(0, 0, kSourceWidth, 300)];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"source"];
    [col setEditable:YES];
    PLImageTextCell *cell = [[PLImageTextCell alloc] initTextCell:@""];
    [cell setLineBreakMode:NSLineBreakByTruncatingTail];
    [col setDataCell:cell];
    [col setWidth:kSourceWidth - 4];
    [_sourceList addTableColumn:col];
    [_sourceList setOutlineTableColumn:col];
    [_sourceList setHeaderView:nil];
    [_sourceList setRowHeight:METRICS_ROW_HEIGHT];
    [_sourceList setIndentationPerLevel:6];
    NSColor *sourceColor = [NSColor colorWithCalibratedRed:0.87 green:0.89 blue:0.92 alpha:1];
    [_sourceList setBackgroundColor:sourceColor];
    [_sourceList setUsesAlternatingRowBackgroundColors:NO];
    [_sourceList setDataSource:(id)self];
    [_sourceList setDelegate:(id)self];
    [_sourceList setTarget:self];
    [_sourceList setAction:@selector(sourceClicked:)];
    [_sourceList setDoubleAction:@selector(sourceDoubleClicked:)];
    [_sourceList setMenu:[self sourceListMenu]];
    [_sourceList registerForDraggedTypes:@[PLPhotoIDsPboardType, NSFilenamesPboardType]];
    _sourceScroll = [[NSScrollView alloc] initWithFrame:[_sourcePane bounds]];
    [_sourceScroll setHasVerticalScroller:YES];
    [_sourceScroll setBorderType:NSNoBorder];
    [_sourceScroll setAutohidesScrollers:YES];
    [_sourceScroll setBackgroundColor:sourceColor];
    [_sourceScroll setDrawsBackground:YES];
    [_sourceScroll setDocumentView:_sourceList];
    [_sourceScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_sourcePane addSubview:_sourceScroll];
}

- (void)buildEventBar
{
    _eventBar = [[PLBarView alloc] initWithFrame:NSMakeRect(0, 0, 400, PLBarHeight)];
    _eventBar.hairlineAtTop = NO;
    _eventBackButton = PLMakeBarButton(@"back", self, @selector(closeEvent:), NSLocalizedString(@"Back to all events", nil));
    PLPlaceInBar(@[_eventBackButton], _eventBar, METRICS_SPACE_8);
    _eventTitleLabel = PLMakeLabel(@"", METRICS_FONT_SYSTEM_BOLD_13);
    [[_eventTitleLabel cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [_eventTitleLabel setAlignment:NSCenterTextAlignment];
    [_eventBar addSubview:_eventTitleLabel];
    [_eventBar setHidden:YES];
    [_contentPane addSubview:_eventBar];
}

- (void)buildGrid
{
    _gridScroll = [[NSScrollView alloc] initWithFrame:[_contentPane bounds]];
    [_gridScroll setHasVerticalScroller:YES];
    [_gridScroll setAutohidesScrollers:YES];
    [_gridScroll setBorderType:NSNoBorder];
    [_gridScroll setBackgroundColor:gridColor()];
    [_gridScroll setDrawsBackground:YES];
    _grid = [[PLPhotoGridView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth([_contentPane bounds]), 100)];
    _grid.dataSource = self;
    _grid.delegate = self;
    _grid.thumbnailSize = [_sizeSlider doubleValue];
    [_gridScroll setDocumentView:_grid];
    // Steps through rows rather than pixels with the wheel
    [_gridScroll setLineScroll:METRICS_THUMBNAIL_MIN_SIDE];
    [_contentPane addSubview:_gridScroll];
    [_grid setMenu:[self gridMenu]];
    [self applyCaptionPreferences];
}

- (NSMenu *)gridMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Photos", nil)];
    [menu addItemWithTitle:NSLocalizedString(@"Get Info", nil) action:@selector(toggleInfo:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Edit", nil) action:@selector(editPhoto:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:NSLocalizedString(@"Rotate Left", nil) action:@selector(rotateLeft:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Rotate Right", nil) action:@selector(rotateRight:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:NSLocalizedString(@"New Album from Selection", nil) action:@selector(newAlbumFromSelection:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Make Key Photo", nil) action:@selector(makeKeyPhoto:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Export...", nil) action:@selector(exportPhotos:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:NSLocalizedString(@"Put Back", nil) action:@selector(putBack:) keyEquivalent:@""];
    [menu addItemWithTitle:NSLocalizedString(@"Move to Trash", nil) action:@selector(delete:) keyEquivalent:@""];
    return menu;
}

- (void)applyCaptionPreferences
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    BOOL events = self.state.showsEvents;
    _grid.captionLines = events ? 2 : ([d boolForKey:PLDefaultsShowTitles] ? 1 : 0);
    _grid.showsRatings = !events && [d boolForKey:PLDefaultsShowRatings];
}

- (void)preferencesChanged:(NSNotification *)n
{
    [self preferencesDidChange];
}

- (void)preferencesDidChange
{
    [self applyCaptionPreferences];
    [_grid reloadData];
}

#pragma mark - Layout

- (void)paneFrameChanged:(NSNotification *)n
{
    [self layoutContent];
}

- (void)sourcePaneFrameChanged:(NSNotification *)n
{
    [_sourceScroll setFrame:[_sourcePane bounds]];
}

- (void)layoutContent
{
    NSRect b = [_contentPane bounds];
    CGFloat top = 0;
    BOOL header = self.state.showsEventHeader;
    [_eventBar setHidden:!header];
    if (header) {
        [_eventBar setFrame:NSMakeRect(0, 0, NSWidth(b), PLBarHeight)];
        CGFloat left = NSMaxX([_eventBackButton frame]) + METRICS_SPACE_8;
        [_eventTitleLabel setFrame:NSMakeRect(left, floor((PLBarHeight - METRICS_ROW_HEIGHT) / 2),
                                              NSWidth(b) - 2 * left, METRICS_ROW_HEIGHT)];
        [_eventBar setNeedsDisplay:YES];
        top = PLBarHeight;
    }
    NSRect rest = NSMakeRect(0, top, NSWidth(b), NSHeight(b) - top);
    BOOL card = _selectedSource.kind == PLSourceDevice && !_viewing;
    [[_cardPane view] setHidden:!card];
    [_gridScroll setHidden:_viewing || card];
    if (card) {
        [self layoutViewerIn:NSZeroRect];
        [_cardPane layoutInRect:rest];
    } else if (_viewing) {
        [self layoutViewerIn:rest];
    } else {
        [self layoutViewerIn:NSZeroRect];
        [_gridScroll setFrame:rest];
        [_grid fitToScrollView];
    }
    // Views shown again draw where the views hidden were
    [_contentPane setNeedsDisplay:YES];
}

- (CGFloat)splitView:(NSSplitView *)split constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
    return 140;
}

- (CGFloat)splitView:(NSSplitView *)split constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
    return 340;
}

- (void)splitView:(NSSplitView *)split resizeSubviewsWithOldSize:(NSSize)oldSize
{
    // The sources keep their width; the photos take what the window gains
    NSRect b = [split bounds];
    CGFloat divider = [split dividerThickness];
    CGFloat left = MIN(NSWidth([_sourcePane frame]), NSWidth(b) - 300);
    [_sourcePane setFrame:NSMakeRect(0, 0, left, NSHeight(b))];
    [_contentPane setFrame:NSMakeRect(left + divider, 0, NSWidth(b) - left - divider, NSHeight(b))];
}

#pragma mark - What is shown

static BOOL textHas(NSString *text, NSString *word)
{
    return text != nil && [text rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound;
}

/// Every word of the search is in the photo's title, file name,
/// keywords, description, camera or event.
- (BOOL)photo:(PLPhoto *)p matchesWords:(NSArray *)words
{
    NSString *event = [_library eventNameOfPhoto:p];
    for (NSString *word in words) {
        BOOL found = textHas([p displayTitle], word) || textHas(p.originalName, word)
            || textHas(p.photoDescription, word) || textHas([p cameraName], word) || textHas(event, word);
        for (NSString *k in p.keywords) {
            found = found || textHas(k, word);
        }
        if (!found) {
            return NO;
        }
    }
    return YES;
}

- (NSArray *)searchWords
{
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *w in [_appliedSearch componentsSeparatedByCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([w length] > 0) {
            [words addObject:w];
        }
    }
    return words;
}

- (NSArray *)photosOfSource
{
    PLSourceItem *s = _selectedSource;
    switch (s.kind) {
    case PLSourceEvents:
        return _openEvent ? [_library photosInEvent:_openEvent] : [_library photos];
    case PLSourcePhotos:
        return [_library photos];
    case PLSourceLastImport:
        return [_library lastImportPhotos];
    case PLSourceLastMonths: {
        NSDateComponents *back = [[NSDateComponents alloc] init];
        [back setMonth:-12];
        NSDate *since = [[NSCalendar currentCalendar] dateByAddingComponents:back toDate:[NSDate date] options:0];
        return [_library photosTakenSince:since];
    }
    case PLSourceAlbum:
    case PLSourceSmartAlbum:
        return s.album ? [_library photosInAlbum:s.album now:[NSDate date]] : @[];
    case PLSourceFolder:
        return @[];
    case PLSourceTrash:
        return [_library trashedPhotos];
    case PLSourceDevice:
        // The card's files are the import view's, not photos of the library
        return @[];
    }
    return @[];
}

/// Reads the source's photos again, keeping what is chosen.
- (void)reloadPhotos
{
    _reloadPending = NO;
    if (_openEvent && [_library eventWithID:_openEvent.eventID] == nil) {
        // The event went (its photos were moved to the Trash)
        _openEvent = nil;
    }
    NSArray *chosenPhotos = [self selectedPhotos];
    NSArray *chosenEvents = self.state.showsEvents ? [self selectedEvents] : @[];

    _sourcePhotos = [[self photosOfSource] copy];
    NSArray *words = [self searchWords];
    if ([words count] == 0) {
        _shownPhotos = _sourcePhotos;
    } else {
        NSMutableArray *shown = [NSMutableArray array];
        for (PLPhoto *p in _sourcePhotos) {
            if ([self photo:p matchesWords:words]) {
                [shown addObject:p];
            }
        }
        _shownPhotos = shown;
    }
    [_eventPhotos removeAllObjects];
    [_itemOfPhotoID removeAllObjects];
    BOOL events = _selectedSource.kind == PLSourceEvents && _openEvent == nil;
    if (events) {
        NSMutableArray *shownEvents = [NSMutableArray array];
        for (PLEvent *e in [_library events]) {
            NSArray *photos = [_library photosInEvent:e];
            if ([words count] > 0) {
                NSMutableArray *kept = [NSMutableArray array];
                for (PLPhoto *p in photos) {
                    if ([self photo:p matchesWords:words]) {
                        [kept addObject:p];
                    }
                }
                photos = kept;
            }
            if ([photos count] == 0) {
                continue;
            }
            _eventPhotos[@(e.eventID)] = photos;
            for (PLPhoto *p in photos) {
                _itemOfPhotoID[@(p.photoID)] = @([shownEvents count]);
            }
            [shownEvents addObject:e];
        }
        _shownEvents = shownEvents;
    } else {
        _shownEvents = @[];
        [_shownPhotos enumerateObjectsUsingBlock:^(PLPhoto *p, NSUInteger i, BOOL *stop) {
            self->_itemOfPhotoID[@(p.photoID)] = @(i);
        }];
    }

    if (_viewing) {
        [self viewerPhotosDidChange];
    }
    [self updateView];
    [self applyCaptionPreferences];
    [_grid reloadData];

    NSMutableIndexSet *keep = [NSMutableIndexSet indexSet];
    if (events) {
        for (PLEvent *e in chosenEvents) {
            NSUInteger i = [_shownEvents indexOfObject:e];
            if (i != NSNotFound) {
                [keep addIndex:i];
            }
        }
    } else {
        for (PLPhoto *p in chosenPhotos) {
            NSNumber *i = _itemOfPhotoID[@(p.photoID)];
            if (i) {
                [keep addIndex:[i unsignedIntegerValue]];
            }
        }
    }
    [_grid selectIndexes:keep];
    // The photos not on disk yet are made after those in view
    [_thumbnails prepareThumbnailsForPhotos:_shownPhotos];
    [self updateView];
}

- (void)libraryDidChange:(NSNotification *)n
{
    // Many changes come at once (an import, a rating for 100 photos):
    // one reload after them
    if (_reloadPending) {
        return;
    }
    _reloadPending = YES;
    [self performSelector:@selector(libraryChangesDone) withObject:nil afterDelay:0];
}

- (void)libraryChangesDone
{
    if (!_reloadPending) {
        return;
    }
    [self reloadSources];
    [self reloadPhotos];
    [_infoPanel refresh];
}

- (void)thumbnailDidLoad:(NSNotification *)n
{
    NSNumber *photoID = [n userInfo][@"photoID"];
    NSNumber *item = _itemOfPhotoID[photoID];
    if (item) {
        [_grid reloadItems:[NSIndexSet indexSetWithIndex:[item unsignedIntegerValue]]];
    }
    if (_viewing && [[self viewerPhoto] photoID] == [photoID longLongValue] && _viewer.image == nil) {
        [self showViewerPhoto];
    }
}

#pragma mark - Choosing

- (NSArray *)selectedPhotos
{
    NSIndexSet *chosen = [_grid selectedIndexes];
    if (self.state.showsEvents) {
        NSMutableArray *photos = [NSMutableArray array];
        for (PLEvent *e in [self selectedEvents]) {
            [photos addObjectsFromArray:_eventPhotos[@(e.eventID)] ?: @[]];
        }
        return photos;
    }
    NSMutableArray *photos = [NSMutableArray array];
    [chosen enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < [self->_shownPhotos count]) {
            [photos addObject:self->_shownPhotos[i]];
        }
    }];
    return photos;
}

- (NSArray *)selectedEvents
{
    NSMutableArray *events = [NSMutableArray array];
    [[_grid selectedIndexes] enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < [self->_shownEvents count]) {
            [events addObject:self->_shownEvents[i]];
        }
    }];
    return events;
}

- (NSArray *)targetPhotos
{
    if (_viewing) {
        PLPhoto *p = [self viewerPhoto];
        return p ? @[p] : @[];
    }
    return [self selectedPhotos];
}

- (PLAlbum *)selectedAlbum
{
    return _selectedSource.album;
}

#pragma mark - The view state

- (PLViewInputs *)viewInputs
{
    PLViewInputs *in = [[PLViewInputs alloc] init];
    in.source = _selectedSource ? _selectedSource.kind : PLSourceEvents;
    in.sourceName = _selectedSource.title;
    in.openEventName = _openEvent ? (_openEvent.name ?: @"") : nil;
    BOOL events = in.source == PLSourceEvents && _openEvent == nil;
    in.itemCount = events ? [_shownEvents count] : [_shownPhotos count];
    in.sourceCount = [_sourcePhotos count];
    in.searchText = _appliedSearch;
    in.selectionCount = [[_grid selectedIndexes] count];
    if (in.source == PLSourceDevice) {
        in.itemCount = [_cardPane itemCount];
        in.sourceCount = in.itemCount;
        in.selectionCount = [_cardPane selectionCount];
    }
    in.viewing = _viewing;
    in.cropping = _cropping;
    if (_viewing) {
        in.photoCount = [_viewerPhotos count];
        in.viewerIndex = _viewerIndex;
        in.photoEdited = ![[self viewerPhoto].edits isOriginal];
    } else {
        long long bytes = 0;
        for (PLPhoto *p in _shownPhotos) {
            bytes += p.fileSize;
        }
        in.photoCount = [_shownPhotos count];
        in.photoBytes = bytes;
        NSArray *chosen = in.selectionCount == 1 && !events ? [self selectedPhotos] : @[];
        in.photoEdited = [chosen count] == 1 && ![[chosen[0] edits] isOriginal];
    }
    in.importing = [_importer importing];
    in.importDone = _importDone;
    in.importTotal = _importTotal;
    return in;
}

- (void)updateView
{
    BOOL hadEvents = self.state.showsEvents;
    BOOL hadHeader = self.state.showsEventHeader;
    self.state = [PLViewState stateWithInputs:[self viewInputs]];
    PLViewState *s = self.state;
    NSString *status = s.statusLine;
    if (_selectedSource.kind == PLSourceDevice && ![_importer importing]) {
        status = [_cardPane statusLine];
    }
    [_statusLabel setStringValue:_progressText ?: status ?: @""];
    _grid.emptyMessage = s.emptyMessage;
    [_eventTitleLabel setStringValue:s.eventHeaderTitle ?: @""];
    [_sizeSlider setEnabled:s.sizeSliderEnabled];
    [_searchField setEnabled:s.searchEnabled];
    [[_searchField cell] setPlaceholderString:s.searchPlaceholder];
    [_rotateControl setEnabled:s.rotateEnabled];
    [_editControl setEnabled:s.editEnabled && !_viewing];
    [_infoControl setEnabled:YES];
    [_slideshowControl setEnabled:s.slideshowEnabled];
    [_exportControl setEnabled:s.exportEnabled];
    [_importControl setEnabled:![_importer importing]];
    [_slideshowButton setEnabled:s.slideshowEnabled];
    [_addButton setEnabled:!_cropping];
    if (hadEvents != s.showsEvents || hadHeader != s.showsEventHeader) {
        [self applyCaptionPreferences];
        [self layoutContent];
    }
    if (_viewing) {
        [self updateEditBar];
    }
    if ([_infoPanel isVisible]) {
        [_infoPanel showPhotos:[self targetPhotos]];
    }
    [_adjustPanel setEnabled:s.editToolsEnabled];
}

#pragma mark - The grid's data

- (NSUInteger)numberOfItemsInGridView:(PLPhotoGridView *)grid
{
    return self.state.showsEvents ? [_shownEvents count] : [_shownPhotos count];
}

- (PLPhoto *)photoOfItem:(NSUInteger)index
{
    if (self.state.showsEvents) {
        if (index >= [_shownEvents count]) {
            return nil;
        }
        PLEvent *e = _shownEvents[index];
        NSArray *photos = _eventPhotos[@(e.eventID)];
        PLPhoto *key = [_library photoWithID:e.keyPhotoID];
        // The key photo, if the search left it
        return key && [photos containsObject:key] ? key : [photos firstObject];
    }
    return index < [_shownPhotos count] ? _shownPhotos[index] : nil;
}

- (NSImage *)gridView:(PLPhotoGridView *)grid imageForItem:(NSUInteger)index
{
    PLPhoto *p = [self photoOfItem:index];
    return p ? [_thumbnails thumbnailForPhoto:p] : nil;
}

- (NSSize)gridView:(PLPhotoGridView *)grid sizeOfItem:(NSUInteger)index
{
    PLPhoto *p = [self photoOfItem:index];
    return p ? [p editedSize] : NSMakeSize(4, 3);
}

- (NSString *)gridView:(PLPhotoGridView *)grid titleOfItem:(NSUInteger)index
{
    if (self.state.showsEvents) {
        return index < [_shownEvents count] ? [_shownEvents[index] name] : nil;
    }
    return [[self photoOfItem:index] displayTitle];
}

- (NSString *)gridView:(PLPhotoGridView *)grid subtitleOfItem:(NSUInteger)index
{
    if (self.state.showsEvents && index < [_shownEvents count]) {
        return PLPhotoCount([_eventPhotos[@([_shownEvents[index] eventID])] count]);
    }
    return nil;
}

- (NSInteger)gridView:(PLPhotoGridView *)grid ratingOfItem:(NSUInteger)index
{
    return self.state.showsEvents ? 0 : [[self photoOfItem:index] rating];
}

- (NSUInteger)gridView:(PLPhotoGridView *)grid skimCountOfItem:(NSUInteger)index
{
    if (!self.state.showsEvents || index >= [_shownEvents count]) {
        return 0;
    }
    return [_eventPhotos[@([_shownEvents[index] eventID])] count];
}

- (PLPhoto *)photoOfItem:(NSUInteger)index skim:(NSUInteger)skim
{
    if (index >= [_shownEvents count]) {
        return nil;
    }
    NSArray *photos = _eventPhotos[@([_shownEvents[index] eventID])];
    return skim < [photos count] ? photos[skim] : nil;
}

- (NSImage *)gridView:(PLPhotoGridView *)grid imageForItem:(NSUInteger)index skim:(NSUInteger)skim
{
    PLPhoto *p = [self photoOfItem:index skim:skim];
    return p ? [_thumbnails thumbnailForPhoto:p] : nil;
}

- (NSSize)gridView:(PLPhotoGridView *)grid sizeOfItem:(NSUInteger)index skim:(NSUInteger)skim
{
    PLPhoto *p = [self photoOfItem:index skim:skim];
    return p ? [p editedSize] : NSMakeSize(4, 3);
}

#pragma mark - The grid's delegate

- (void)gridViewSelectionDidChange:(PLPhotoGridView *)grid
{
    [self updateView];
}

- (void)gridView:(PLPhotoGridView *)grid openItem:(NSUInteger)index skim:(NSUInteger)skim
{
    if (self.state.showsEvents) {
        if (index >= [_shownEvents count]) {
            return;
        }
        PLPhoto *skimmed = skim != NSNotFound ? [self photoOfItem:index skim:skim] : nil;
        [self openEvent:_shownEvents[index]];
        if (skimmed) {
            NSNumber *i = _itemOfPhotoID[@(skimmed.photoID)];
            if (i) {
                [_grid selectIndexes:[NSIndexSet indexSetWithIndex:[i unsignedIntegerValue]]];
                [_grid scrollItemToVisible:[i unsignedIntegerValue]];
                [self updateView];
            }
        }
        return;
    }
    if (index < [_shownPhotos count]) {
        [self openViewerWithPhotos:_shownPhotos index:index];
    }
}

- (void)gridViewDeleteSelection:(PLPhotoGridView *)grid
{
    [self delete:grid];
}

- (NSArray *)gridView:(PLPhotoGridView *)grid photoIDsForItems:(NSIndexSet *)items
{
    NSMutableArray *ids = [NSMutableArray array];
    [items enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (self.state.showsEvents) {
            if (i < [self->_shownEvents count]) {
                for (PLPhoto *p in self->_eventPhotos[@([self->_shownEvents[i] eventID])]) {
                    [ids addObject:@(p.photoID)];
                }
            }
        } else if (i < [self->_shownPhotos count]) {
            [ids addObject:@([self->_shownPhotos[i] photoID])];
        }
    }];
    return ids;
}

- (NSArray *)gridView:(PLPhotoGridView *)grid filesForItems:(NSIndexSet *)items
{
    NSMutableArray *files = [NSMutableArray array];
    for (NSNumber *photoID in [self gridView:grid photoIDsForItems:items]) {
        NSString *path = [_folder fileOfPhoto:[_library photoWithID:[photoID longLongValue]]];
        if (path) {
            [files addObject:path];
        }
    }
    return files;
}

- (BOOL)gridView:(PLPhotoGridView *)grid importFiles:(NSArray *)paths
{
    if (_selectedSource.kind == PLSourceTrash) {
        return NO;
    }
    return [self importPaths:paths];
}

#pragma mark - Events

- (void)openEvent:(PLEvent *)event
{
    _openEvent = event;
    [_grid selectIndexes:[NSIndexSet indexSet]];
    [self reloadPhotos];
    [self layoutContent];
    [_grid scrollItemToVisible:0];
}

- (void)closeEvent:(id)sender
{
    if (_openEvent == nil) {
        return;
    }
    PLEvent *was = _openEvent;
    _openEvent = nil;
    [_grid selectIndexes:[NSIndexSet indexSet]];
    [self reloadPhotos];
    [self layoutContent];
    NSUInteger i = [_shownEvents indexOfObject:was];
    if (i != NSNotFound) {
        [_grid selectIndexes:[NSIndexSet indexSetWithIndex:i]];
        [_grid scrollItemToVisible:i];
        [self updateView];
    }
    [_window makeFirstResponder:_grid];
}

#pragma mark - Search and size

- (void)searchChanged:(id)sender
{
    NSString *text = [[_searchField stringValue] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([text isEqual:_appliedSearch]) {
        return;
    }
    _appliedSearch = text;
    [self reloadPhotos];
}

- (void)controlTextDidChange:(NSNotification *)n
{
    if ([n object] == _searchField) {
        [self searchChanged:_searchField];
    }
}

- (void)sizeChanged:(id)sender
{
    _grid.thumbnailSize = round([_sizeSlider doubleValue]);
    _cardPane.thumbnailSize = _grid.thumbnailSize;
    [[NSUserDefaults standardUserDefaults] setDouble:_grid.thumbnailSize forKey:PLDefaultsThumbnailSize];
}

#pragma mark - Importing

- (BOOL)isImporting
{
    return [_importer importing];
}

- (void)cancelImport
{
    [_importer cancel];
}

- (BOOL)importPaths:(NSArray *)paths
{
    if ([_importer importing] || [paths count] == 0) {
        return NO;
    }
    NSSet *known = [self knownPhotoKeys];
    _importer.copiesFiles = [[NSUserDefaults standardUserDefaults] boolForKey:PLDefaultsCopyFiles];
    _importer.verifiesCopies = NO;
    _cardImport = NO;
    _importDone = 0;
    _importTotal = 0;
    BOOL started = [_importer importPaths:paths known:known];
    [self updateView];
    return started;
}

- (void)importer:(PLImporter *)importer didImport:(NSUInteger)done of:(NSUInteger)total
{
    _importDone = done;
    _importTotal = total;
    [self updateView];
}

- (void)importer:(PLImporter *)importer didFinishWithPhotos:(NSArray *)photos skipped:(NSUInteger)skipped
          failed:(NSArray *)failed
{
    _importDone = 0;
    _importTotal = 0;
    if (_cardImport) {
        [self cardImportDidFinishWithPhotos:photos skipped:skipped failed:failed];
        return;
    }
    if ([photos count] > 0) {
        PLEventSplit split = (PLEventSplit)[[NSUserDefaults standardUserDefaults] integerForKey:PLDefaultsEventSplit];
        [_library importPhotos:photos date:[NSDate date] split:split];
        [self selectSourceKind:PLSourceLastImport];
    }
    [self updateView];
    if ([failed count] > 0 || ([photos count] == 0 && skipped > 0)) {
        NSMutableArray *lines = [NSMutableArray array];
        if (skipped > 0) {
            [lines addObject:[NSString stringWithFormat:skipped == 1
                                  ? NSLocalizedString(@"%@ already in the library was left out.", nil)
                                  : NSLocalizedString(@"%@ already in the library were left out.", nil),
                              PLPhotoCount(skipped)]];
        }
        if ([failed count] > 0) {
            NSArray *names = [failed count] > 8 ? [failed subarrayWithRange:NSMakeRange(0, 8)] : failed;
            NSMutableArray *shortNames = [NSMutableArray array];
            for (NSString *f in names) {
                [shortNames addObject:[f lastPathComponent]];
            }
            [lines addObject:[NSString stringWithFormat:[failed count] == 1
                                  ? NSLocalizedString(@"%lu file could not be read: %@%@", nil)
                                  : NSLocalizedString(@"%lu files could not be read: %@%@", nil),
                              (unsigned long)[failed count],
                              [shortNames componentsJoinedByString:@", "], [failed count] > 8 ? @", ..." : @""]];
        }
        NSRunAlertPanel([photos count] > 0 ? NSLocalizedString(@"Some files were not imported", nil) : NSLocalizedString(@"Nothing was imported", nil),
                        @"%@", @"OK", nil, nil, [lines componentsJoinedByString:@"\n\n"]);
    }
}

#pragma mark - Importing from cards

- (void)cardsChanged:(NSNotification *)n
{
    [self reloadDevices:[_cardWatcher cards]];
}

- (BOOL)canEjectCard:(PLCameraCard *)card
{
    return _ejectTool != nil && [PLCardDetector ejectArgumentsForCard:card] != nil;
}

- (void)cardPane:(PLCardImportPane *)pane importPaths:(NSArray *)paths videos:(NSUInteger)videos
       eventName:(NSString *)name
{
    if ([_importer importing] || [paths count] == 0) {
        NSBeep();
        return;
    }
    // A card goes away again: its photos are always copied, and each
    // copy is read back before the library keeps it
    _importer.copiesFiles = YES;
    _importer.verifiesCopies = YES;
    _cardImport = YES;
    _cardEventName = [name copy];
    _cardVideos = videos;
    _importDone = 0;
    _importTotal = 0;
    if ([_importer importPaths:paths known:[self knownPhotoKeys]]) {
        _cardPane.importing = YES;
    } else {
        _cardImport = NO;
    }
    [self updateView];
}

- (void)cardImportDidFinishWithPhotos:(NSArray *)photos skipped:(NSUInteger)skipped failed:(NSArray *)failed
{
    _cardImport = NO;
    _importer.verifiesCopies = NO;
    [_cardPane importDidFinishWithCount:[photos count]];
    if ([photos count] > 0) {
        BOOL named = [_cardEventName length] > 0;
        // A name the person gave makes the import one event
        PLEventSplit split = named ? PLEventSplitImport
                                   : (PLEventSplit)[[NSUserDefaults standardUserDefaults] integerForKey:PLDefaultsEventSplit];
        NSArray *events = [_library importPhotos:photos date:[NSDate date] split:split];
        if (named) {
            for (PLEvent *e in events) {
                [_library renameEvent:e to:_cardEventName];
            }
        }
    }
    PLCardImportResult *result = [[PLCardImportResult alloc] init];
    result.imported = [photos count];
    result.skipped = skipped;
    NSArray *unverified = [_importer unverifiedPaths] ?: @[];
    NSMutableArray *unread = [NSMutableArray arrayWithArray:failed];
    [unread removeObjectsInArray:unverified];
    result.failed = unread;
    result.unverified = unverified;
    result.videos = _cardVideos;
    // The notice waits until the marks and the count follow what is in
    // the library now and the cards are looked at again: while it is
    // open nothing else is shown
    PLCameraCard *card = _cardPane.card;
    __block NSUInteger waiting = 2;
    __weak PLMainWindowController *weakSelf = self;
    void (^ready)(void) = ^{
        if (--waiting == 0) {
            [weakSelf showCardImportNotice:result card:card];
        }
    };
    if (card) {
        [_cardPane showCard:card known:[self knownPhotoKeys] then:ready];
    } else {
        ready();
    }
    [_cardWatcher lookNowThen:ready];
    [self updateView];
}

- (void)showCardImportNotice:(PLCardImportResult *)result card:(PLCameraCard *)card
{
    [self updateView];
    // A card taken out meanwhile cannot be ejected
    BOOL eject = card != nil && [[_cardWatcher cards] containsObject:card] && [self canEjectCard:card];
    NSInteger answer = NSRunAlertPanel([result title], @"%@", NSLocalizedString(@"OK", nil),
                                       eject ? NSLocalizedString(@"Eject", nil) : nil, nil, [result message]);
    // The window takes the keys again, so the first click on it after the
    // notice is a click, not only a return to the window
    [_window makeKeyAndOrderFront:nil];
    if (eject && answer == NSAlertAlternateReturn) {
        [self ejectCard:card];
    }
}

- (void)cardPaneDidChange:(PLCardImportPane *)pane
{
    [self updateView];
}

- (void)cardPaneEject:(PLCardImportPane *)pane
{
    if (pane.card && ![_importer importing]) {
        [self ejectCard:pane.card];
    }
}

- (void)ejectCard:(PLCameraCard *)card
{
    NSArray *steps = [PLCardDetector ejectArgumentsForCard:card];
    NSString *tool = _ejectTool;
    if (tool == nil || steps == nil) {
        return;
    }
    // udisksctl waits for the card to be written out; the window does not
    [NSThread detachNewThreadSelector:@selector(runEject:) toTarget:self
                           withObject:@{@"tool": tool, @"steps": steps, @"name": card.name ?: @""}];
}

- (void)runEject:(NSDictionary *)job
{
    @autoreleasepool {
        BOOL unmounted = NO;
        NSString *failure = nil;
        NSUInteger step = 0;
        for (NSArray *arguments in job[@"steps"]) {
            NSTask *task = [[NSTask alloc] init];
            NSPipe *pipe = [NSPipe pipe];
            [task setLaunchPath:job[@"tool"]];
            [task setArguments:arguments];
            [task setStandardOutput:pipe];
            [task setStandardError:pipe];
            int status = -1;
            NSString *output = nil;
            @try {
                [task launch];
                // Read before waiting, so a tool that says much never
                // blocks on a full pipe
                NSData *said = [[pipe fileHandleForReading] readDataToEndOfFile];
                [task waitUntilExit];
                status = [task terminationStatus];
                output = [[NSString alloc] initWithData:said encoding:NSUTF8StringEncoding];
            } @catch (NSException *e) {
                status = -1;
            }
            BOOL ok = status == 0;
            if (step == 0) {
                unmounted = ok;
                if (!ok) {
                    failure = [PLCardDetector ejectFailureMessageForTool:job[@"tool"] arguments:arguments
                                                                  status:status output:output];
                }
            }
            // Powering off is only worth it once the card is let go; a
            // reader that cannot be powered off is still safe to unplug
            if (!ok) {
                break;
            }
            step++;
        }
        NSString *name = job[@"name"];
        __weak PLMainWindowController *weakSelf = self;
        PLOnMainThread(^{
            PLMainWindowController *controller = weakSelf;
            [controller.cardWatcher lookNow];
            if (!unmounted) {
                NSRunAlertPanel([NSString stringWithFormat:NSLocalizedString(@"\"%@\" could not be ejected", nil), name],
                                @"%@", NSLocalizedString(@"OK", nil), nil, nil,
                                failure ?: @"");
            }
        });
    }
}

#pragma mark - Window

- (void)windowWillClose:(NSNotification *)n
{
    [_infoPanel close];
    [_adjustPanel close];
}

@end
