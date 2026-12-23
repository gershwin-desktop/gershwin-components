/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLCardImportPane.h"
#import "PLCameraCard.h"
#import "PLCardImport.h"
#import "PLPhoto.h"
#import "PLThumbnailCache.h"
#import "PLPhotoGridView.h"
#import "PLMainThread.h"
#import "PLBars.h"
#import "PLGlyphs.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

/// Pictures of a card kept in memory; the rest are made again.
static const NSUInteger kCachedPictures = 400;

@interface PLCardPaneView : NSView
@end

@implementation PLCardPaneView

- (BOOL)isFlipped
{
    return YES;
}

@end

@interface PLCardImportPane () <PLPhotoGridDataSource, PLPhotoGridDelegate>
@end

@implementation PLCardImportPane
{
    PLThumbnailCache *_thumbnails;
    PLCardPaneView *_view;
    PLBarView *_header;
    NSTextField *_titleLabel;
    NSButton *_ejectButton;
    NSScrollView *_gridScroll;
    PLPhotoGridView *_grid;
    PLBarView *_footer;
    NSTextField *_eventLabel;
    NSTextField *_eventField;
    NSButton *_importAllButton;
    NSButton *_importSelectedButton;
    NSArray *_items;
    /// Item path -> its index, to redraw a picture that arrives.
    NSMutableDictionary *_indexOfPath;
    NSCache *_pictures;
    /// Pictures being made, and those that could not be.
    NSMutableSet *_requested;
    NSMutableSet *_unmadePictures;
    /// Counts the cards shown, so a slow read of an earlier one is dropped.
    NSUInteger _generation;
    BOOL _reading;
    /// Run when the card being read is shown.
    NSMutableArray *_whenRead;
}

- (instancetype)initWithThumbnails:(PLThumbnailCache *)thumbnails
{
    self = [super init];
    if (self) {
        _thumbnails = thumbnails;
        _items = @[];
        _indexOfPath = [NSMutableDictionary dictionary];
        _pictures = [[NSCache alloc] init];
        [_pictures setCountLimit:kCachedPictures];
        _requested = [NSMutableSet set];
        _whenRead = [NSMutableArray array];
        _unmadePictures = [NSMutableSet set];
        [self buildViews];
    }
    return self;
}

- (void)buildViews
{
    _view = [[PLCardPaneView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];

    _header = [[PLBarView alloc] initWithFrame:NSMakeRect(0, 0, 400, PLBarHeight)];
    _header.hairlineAtTop = NO;
    _titleLabel = PLMakeLabel(@"", METRICS_FONT_SYSTEM_BOLD_13);
    [_titleLabel setAlignment:NSCenterTextAlignment];
    [[_titleLabel cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [[_titleLabel cell] setWraps:NO];
    [_header addSubview:_titleLabel];
    _ejectButton = PLMakeBarButton(@"eject", self, @selector(eject:), NSLocalizedString(@"Eject the card", nil));
    [_header addSubview:_ejectButton];
    [_view addSubview:_header];

    _gridScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, PLBarHeight, 400, 200)];
    [_gridScroll setHasVerticalScroller:YES];
    [_gridScroll setAutohidesScrollers:YES];
    [_gridScroll setBorderType:NSNoBorder];
    [_gridScroll setBackgroundColor:[NSColor colorWithCalibratedWhite:0.97 alpha:1]];
    [_gridScroll setDrawsBackground:YES];
    _grid = [[PLPhotoGridView alloc] initWithFrame:NSMakeRect(0, 0, 400, 100)];
    _grid.dataSource = self;
    _grid.delegate = self;
    _grid.captionLines = 1;
    _grid.thumbnailSize = METRICS_THUMBNAIL_DEFAULT_SIDE;
    [_gridScroll setDocumentView:_grid];
    [_gridScroll setLineScroll:METRICS_THUMBNAIL_MIN_SIDE];
    [_view addSubview:_gridScroll];

    _footer = [[PLBarView alloc] initWithFrame:NSMakeRect(0, 0, 400, PLBarHeight)];
    _footer.hairlineAtTop = YES;
    _eventLabel = PLMakeLabel(NSLocalizedString(@"Event Name:", nil), METRICS_FONT_SYSTEM_REGULAR_13);
    [[_eventLabel cell] setWraps:NO];
    [_eventLabel sizeToFit];
    [_footer addSubview:_eventLabel];
    _eventField = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, METRICS_NAME_FIELD_MIN_WIDTH,
                                                                METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_eventField setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [[_eventField cell] setPlaceholderString:NSLocalizedString(@"Optional", nil)];
    [[_eventField cell] setScrollable:YES];
    [_eventField setToolTip:NSLocalizedString(@"The imported photos make one event with this name; without one they are grouped by date", nil)];
    [_footer addSubview:_eventField];
    _importAllButton = PLMakePushButton(NSLocalizedString(@"Import All New", nil), self, @selector(importAllNew:));
    _importSelectedButton = PLMakePushButton(NSLocalizedString(@"Import Selected", nil), self,
                                             @selector(importSelected:));
    [_importSelectedButton setKeyEquivalent:@"\r"];
    [_footer addSubview:_importAllButton];
    [_footer addSubview:_importSelectedButton];
    [_view addSubview:_footer];
    [self updateControls];
}

- (NSView *)view
{
    return _view;
}

#pragma mark - Layout

/// The footer holds one row when the field and the buttons fit side by
/// side, else the buttons go under the field.
- (BOOL)footerFitsOneRow:(CGFloat)width
{
    CGFloat needed = METRICS_SPACE_12 + NSWidth([_eventLabel frame]) + METRICS_SPACE_8 + METRICS_NAME_FIELD_MIN_WIDTH
        + METRICS_SPACE_16 + NSWidth([_importAllButton frame]) + METRICS_BUTTON_HORIZ_INTERSPACE
        + NSWidth([_importSelectedButton frame]) + METRICS_SPACE_12;
    return width >= needed;
}

- (void)layoutInRect:(NSRect)rect
{
    [_view setFrame:rect];
    CGFloat width = NSWidth(rect);
    CGFloat height = NSHeight(rect);

    [_header setFrame:NSMakeRect(0, 0, width, PLBarHeight)];
    CGFloat ejectX = width - METRICS_SPACE_8 - METRICS_BEVEL_BUTTON_WIDTH;
    [_ejectButton setFrameOrigin:NSMakePoint(ejectX, floor((PLBarHeight - METRICS_BEVEL_BUTTON_HEIGHT) / 2))];
    // The title is centered on the pane, clear of Eject on either side
    CGFloat side = METRICS_SPACE_8 * 2 + METRICS_BEVEL_BUTTON_WIDTH;
    [_titleLabel setFrame:NSMakeRect(side, floor((PLBarHeight - METRICS_ROW_HEIGHT) / 2), MAX(0, width - 2 * side),
                                     METRICS_ROW_HEIGHT)];

    BOOL oneRow = [self footerFitsOneRow:width];
    CGFloat field = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    CGFloat footerHeight = oneRow ? field + 2 * METRICS_SPACE_8
                                  : field + METRICS_SPACE_12 + METRICS_BUTTON_HEIGHT + 2 * METRICS_SPACE_8;
    CGFloat footerY = height - footerHeight;
    [_footer setFrame:NSMakeRect(0, footerY, width, footerHeight)];
    // The footer is not flipped: its rows are placed from its bottom
    CGFloat buttonsY = METRICS_SPACE_8 + floor((oneRow ? field - METRICS_BUTTON_HEIGHT : 0) / 2);
    CGFloat fieldY = oneRow ? METRICS_SPACE_8 : footerHeight - METRICS_SPACE_8 - field;
    CGFloat x = width - METRICS_SPACE_12 - NSWidth([_importSelectedButton frame]);
    [_importSelectedButton setFrameOrigin:NSMakePoint(x, buttonsY)];
    x -= METRICS_BUTTON_HORIZ_INTERSPACE + NSWidth([_importAllButton frame]);
    [_importAllButton setFrameOrigin:NSMakePoint(x, buttonsY)];
    CGFloat left = METRICS_SPACE_12;
    NSRect label = [_eventLabel frame];
    [_eventLabel setFrameOrigin:NSMakePoint(left, fieldY + floor((field - NSHeight(label)) / 2))];
    left += NSWidth(label) + METRICS_SPACE_8;
    // On a row of its own the field ends where the buttons under it end,
    // so the two rows share one right edge
    CGFloat right = oneRow ? x - METRICS_SPACE_16 : width - METRICS_SPACE_12;
    CGFloat fieldWidth = oneRow ? MIN(METRICS_NAME_FIELD_MAX_WIDTH, right - left) : right - left;
    [_eventField setFrame:NSMakeRect(left, fieldY, MAX(0, fieldWidth), field)];

    [_gridScroll setFrame:NSMakeRect(0, PLBarHeight, width, MAX(0, footerY - PLBarHeight))];
    [_grid fitToScrollView];
    [_view setNeedsDisplay:YES];
}

- (void)setThumbnailSize:(CGFloat)size
{
    _thumbnailSize = size;
    _grid.thumbnailSize = size;
}

#pragma mark - The card

- (void)showCard:(PLCameraCard *)card known:(NSSet *)known
{
    [self showCard:card known:known then:nil];
}

- (void)runWhenRead
{
    NSArray *blocks = [_whenRead copy];
    [_whenRead removeAllObjects];
    for (void (^done)(void) in blocks) {
        done();
    }
}

- (void)showCard:(PLCameraCard *)card known:(NSSet *)known then:(void (^)(void))done
{
    if (done) {
        [_whenRead addObject:[done copy]];
    }
    BOOL same = [card isEqual:_card];
    _card = card;
    _generation++;
    if (!same) {
        _items = @[];
        [_indexOfPath removeAllObjects];
        [_pictures removeAllObjects];
        [_requested removeAllObjects];
        [_unmadePictures removeAllObjects];
        [_eventField setStringValue:@""];
        [_grid selectIndexes:[NSIndexSet indexSet]];
        [_grid reloadData];
    }
    if (card == nil) {
        [self runWhenRead];
        return;
    }
    _reading = YES;
    [self updateControls];
    NSDictionary *job = @{@"dcim": card.dcimPath, @"known": [known copy] ?: [NSSet set],
                          @"generation": @(_generation)};
    // Reading every header on a card takes a while; the window goes on
    [NSThread detachNewThreadSelector:@selector(readCard:) toTarget:self withObject:job];
}

- (void)readCard:(NSDictionary *)job
{
    @autoreleasepool {
        NSArray *items = [PLCardContents itemsInFolder:job[@"dcim"]];
        [PLCardContents markItems:items known:job[@"known"]];
        NSUInteger generation = [job[@"generation"] unsignedIntegerValue];
        __weak PLCardImportPane *weakSelf = self;
        PLOnMainThread(^{
            [weakSelf cardRead:items generation:generation];
        });
    }
}

- (void)cardRead:(NSArray *)items generation:(NSUInteger)generation
{
    if (generation != _generation) {
        return;
    }
    _reading = NO;
    _items = items;
    [_indexOfPath removeAllObjects];
    [items enumerateObjectsUsingBlock:^(PLCardItem *item, NSUInteger i, BOOL *stop) {
        self->_indexOfPath[item.path] = @(i);
    }];
    [_grid reloadData];
    [_grid selectIndexes:[PLCardContents newIndexesOfItems:items]];
    [self updateControls];
    [_delegate cardPaneDidChange:self];
    [self runWhenRead];
}

- (NSUInteger)itemCount
{
    return [_items count];
}

- (NSUInteger)selectionCount
{
    return [[_grid selectedIndexes] count];
}

- (NSString *)statusLine
{
    if (_reading && [_items count] == 0) {
        return @"";
    }
    return [PLCardContents statusLineForItems:_items selected:[self selectionCount]];
}

- (void)setTitle:(NSString *)title
{
    _title = [title copy];
    [_titleLabel setStringValue:title ?: @""];
}

- (void)setEjectEnabled:(BOOL)enabled
{
    _ejectEnabled = enabled;
    [self updateControls];
}

- (void)setImporting:(BOOL)importing
{
    _importing = importing;
    [self updateControls];
}

- (void)importDidFinishWithCount:(NSUInteger)imported
{
    [_eventField setStringValue:[PLCardContents eventNameAfterImport:[self eventName] imported:imported]];
    self.importing = NO;
}

- (void)updateControls
{
    BOOL ready = !_importing && !_reading && _card != nil;
    NSArray *chosen = [PLCardContents pathsOfItems:_items atIndexes:[_grid selectedIndexes]];
    [_importSelectedButton setEnabled:ready && [chosen count] > 0];
    [_importAllButton setEnabled:ready && [[PLCardContents newIndexesOfItems:_items] count] > 0];
    [_eventField setEnabled:!_importing];
    [_ejectButton setHidden:!_ejectEnabled];
    [_ejectButton setEnabled:_ejectEnabled && !_importing];
    if (_reading && [_items count] == 0) {
        _grid.emptyMessage = NSLocalizedString(@"Reading the card...", nil);
    } else {
        _grid.emptyMessage = NSLocalizedString(@"There are no photos on this card.", nil);
    }
}

#pragma mark - Actions

- (NSString *)eventName
{
    return [[_eventField stringValue] stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/// VIDEOINDEXES are the items whose videos the notice counts; nil for
/// all of them.
- (void)importIndexes:(NSIndexSet *)indexes videosOf:(NSIndexSet *)videoIndexes
{
    NSArray *paths = [PLCardContents pathsOfItems:_items atIndexes:indexes];
    if ([paths count] == 0 || _importing) {
        NSBeep();
        return;
    }
    NSUInteger videos = [PLCardContents videosLeftOfItems:_items atIndexes:videoIndexes];
    [_delegate cardPane:self importPaths:paths videos:videos eventName:[self eventName]];
}

- (void)importSelected:(id)sender
{
    [self importIndexes:[_grid selectedIndexes] videosOf:[_grid selectedIndexes]];
}

- (void)importAllNew:(id)sender
{
    NSIndexSet *fresh = [PLCardContents newIndexesOfItems:_items];
    [_grid selectIndexes:fresh];
    [self importIndexes:fresh videosOf:nil];
}

- (void)eject:(id)sender
{
    [_delegate cardPaneEject:self];
}

#pragma mark - The grid

- (NSUInteger)numberOfItemsInGridView:(PLPhotoGridView *)grid
{
    return [_items count];
}

/// What a video shows: a strip of film on gray, for no frame of it is read.
- (NSImage *)videoPicture
{
    static NSImage *picture;
    if (picture == nil) {
        NSSize size = NSMakeSize(METRICS_THUMBNAIL_DEFAULT_SIDE, METRICS_THUMBNAIL_DEFAULT_SIDE * 3 / 4);
        picture = [[NSImage alloc] initWithSize:size];
        [picture lockFocus];
        [[NSColor colorWithCalibratedWhite:0.35 alpha:1] set];
        NSRectFill(NSMakeRect(0, 0, size.width, size.height));
        CGFloat side = METRICS_THUMBNAIL_MIN_SIDE;
        NSImage *film = [PLGlyphs imageNamed:@"video" size:side color:[NSColor colorWithCalibratedWhite:0.85 alpha:1]];
        [film drawInRect:NSMakeRect(floor((size.width - side) / 2), floor((size.height - side) / 2), side, side)
                fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1];
        [picture unlockFocus];
    }
    return picture;
}

- (NSImage *)gridView:(PLPhotoGridView *)grid imageForItem:(NSUInteger)index
{
    if (index >= [_items count]) {
        return nil;
    }
    PLCardItem *item = _items[index];
    if (item.video) {
        return [self videoPicture];
    }
    NSImage *picture = [_pictures objectForKey:item.path];
    if (picture || [_requested containsObject:item.path] || [_unmadePictures containsObject:item.path]) {
        return picture;
    }
    [_requested addObject:item.path];
    // The photo as the importer would see it, read where it is on the card
    PLPhoto *photo = [[PLPhoto alloc] init];
    photo.path = item.path;
    photo.referenced = YES;
    photo.originalName = [item name];
    photo.orientation = item.orientation;
    photo.width = item.width;
    photo.height = item.height;
    NSString *path = item.path;
    __weak PLCardImportPane *weakSelf = self;
    // A channel of its own per file, so no picture asked for replaces another
    [_thumbnails renderPhoto:photo edits:nil maxSide:PLThumbnailSide channel:[@"card:" stringByAppendingString:path]
                  completion:^(NSImage *image) {
        [weakSelf picture:image arrivedFor:path];
    }];
    return nil;
}

- (void)picture:(NSImage *)image arrivedFor:(NSString *)path
{
    [_requested removeObject:path];
    // One that could not be made is not tried again for this card
    if (image == nil) {
        [_unmadePictures addObject:path];
        return;
    }
    [_pictures setObject:image forKey:path];
    NSNumber *index = _indexOfPath[path];
    if (index) {
        [_grid reloadItems:[NSIndexSet indexSetWithIndex:[index unsignedIntegerValue]]];
    }
}

- (NSSize)gridView:(PLPhotoGridView *)grid sizeOfItem:(NSUInteger)index
{
    if (index >= [_items count]) {
        return NSMakeSize(3, 2);
    }
    PLCardItem *item = _items[index];
    if (item.video) {
        return [[self videoPicture] size];
    }
    return item.width > 0 && item.height > 0 ? NSMakeSize(item.width, item.height) : NSMakeSize(3, 2);
}

- (NSString *)gridView:(PLPhotoGridView *)grid titleOfItem:(NSUInteger)index
{
    return index < [_items count] ? [_items[index] name] : nil;
}

- (BOOL)gridView:(PLPhotoGridView *)grid dimsItem:(NSUInteger)index
{
    return index < [_items count] && ![_items[index] isNew];
}

- (NSString *)gridView:(PLPhotoGridView *)grid badgeOfItem:(NSUInteger)index
{
    if (index >= [_items count]) {
        return nil;
    }
    PLCardItem *item = _items[index];
    if (item.video) {
        return NSLocalizedString(@"Video", nil);
    }
    if (item.unreadable) {
        return NSLocalizedString(@"Unreadable", nil);
    }
    return item.inLibrary ? NSLocalizedString(@"Imported", nil) : nil;
}

- (void)gridViewSelectionDidChange:(PLPhotoGridView *)grid
{
    [self updateControls];
    [_delegate cardPaneDidChange:self];
}

@end
