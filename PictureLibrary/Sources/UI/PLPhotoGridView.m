/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLPhotoGridView.h"
#import "PLGlyphs.h"
#import "AppearanceMetrics.h"
#include <math.h>

NSString *const PLPhotoIDsPboardType = @"io.github.gershwin-desktop.PictureLibrary.PhotoIDs";

// Around each picture, and between the grid and the scroll view's edges
static const CGFloat kPadding = METRICS_SPACE_12;
// The selection's ring around a picture
static const CGFloat kRing = 4.0;
// A line of caption in the small system font
static const CGFloat kCaptionLine = METRICS_SMALL_ROW_HEIGHT;
// How far the pointer moves before a click becomes a drag
static const CGFloat kDragDistance = 4.0;

@implementation PLPhotoGridView
{
    NSMutableIndexSet *_selection;
    NSUInteger _anchor;
    // Dragging a rectangle: where it started and what was chosen before
    BOOL _banding;
    NSPoint _bandStart;
    NSRect _band;
    NSIndexSet *_selectionBeforeBand;
    // A click on an item that may become a drag
    NSUInteger _pressedItem;
    NSPoint _pressPoint;
    NSEvent *_pressEvent;
    // Skimming
    NSUInteger _skimItem;
    NSUInteger _skimIndex;
    NSTrackingRectTag _trackingTag;
    BOOL _dropHighlight;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _selection = [NSMutableIndexSet indexSet];
        _anchor = NSNotFound;
        _skimItem = NSNotFound;
        _skimIndex = NSNotFound;
        _pressedItem = NSNotFound;
        _thumbnailSize = METRICS_THUMBNAIL_DEFAULT_SIDE;
        [self registerForDraggedTypes:@[NSFilenamesPboardType]];
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

- (NSIndexSet *)selectedIndexes
{
    return [_selection copy];
}

- (NSUInteger)count
{
    return [_dataSource numberOfItemsInGridView:self];
}

#pragma mark - Layout

- (CGFloat)cellWidth
{
    return _thumbnailSize + 2 * kPadding;
}

- (CGFloat)captionHeight
{
    return _captionLines * kCaptionLine + (_showsRatings ? kCaptionLine : 0);
}

- (CGFloat)cellHeight
{
    CGFloat caption = [self captionHeight];
    return _thumbnailSize + 2 * kPadding + (caption > 0 ? caption - kPadding / 2 : 0);
}

- (CGFloat)availableWidth
{
    NSScrollView *scroll = [self enclosingScrollView];
    return scroll ? NSWidth([[scroll contentView] bounds]) : NSWidth([self bounds]);
}

- (NSUInteger)columns
{
    return MAX((NSUInteger)1, (NSUInteger)floor((MAX(0, [self availableWidth] - kPadding)) / [self cellWidth]));
}

/// Spare width shared out between the columns, so the grid fills the
/// view evenly at any size.
- (CGFloat)columnStep
{
    NSUInteger cols = [self columns];
    CGFloat spare = [self availableWidth] - kPadding - cols * [self cellWidth];
    return [self cellWidth] + (cols > 1 ? MAX(0, spare) / cols : 0);
}

- (NSRect)cellRectAtIndex:(NSUInteger)index
{
    NSUInteger cols = [self columns];
    CGFloat step = [self columnStep];
    CGFloat left = kPadding / 2 + (step - [self cellWidth]) / 2;
    return NSMakeRect(floor(left + (index % cols) * step), kPadding / 2 + (index / cols) * [self cellHeight],
                      [self cellWidth], [self cellHeight]);
}

/// The square the picture is fitted into.
- (NSRect)pictureSquareInCell:(NSRect)cell
{
    return NSMakeRect(NSMinX(cell) + kPadding, NSMinY(cell) + kPadding, _thumbnailSize, _thumbnailSize);
}

/// The picture of SIZE fitted in the square, standing on its bottom so
/// the captions under a row line up.
- (NSRect)pictureRectForSize:(NSSize)size inSquare:(NSRect)square
{
    if (size.width <= 0 || size.height <= 0) {
        size = NSMakeSize(4, 3);
    }
    CGFloat scale = MIN(NSWidth(square) / size.width, NSHeight(square) / size.height);
    CGFloat w = floor(size.width * scale);
    CGFloat h = floor(size.height * scale);
    return NSMakeRect(floor(NSMidX(square) - w / 2), NSMaxY(square) - h, w, h);
}

- (void)fitToScrollView
{
    NSScrollView *scroll = [self enclosingScrollView];
    NSSize visible = [[scroll contentView] bounds].size;
    NSUInteger cols = [self columns];
    NSUInteger rows = ([self count] + cols - 1) / cols;
    CGFloat height = MAX(visible.height, kPadding + rows * [self cellHeight]);
    if (!NSEqualSizes([self frame].size, NSMakeSize(visible.width, height))) {
        [self setFrameSize:NSMakeSize(visible.width, height)];
    }
    [self setNeedsDisplay:YES];
    [self updateTracking];
}

- (void)resizeWithOldSuperviewSize:(NSSize)size
{
    [super resizeWithOldSuperviewSize:size];
    [self fitToScrollView];
}

- (void)setThumbnailSize:(CGFloat)size
{
    size = MAX(METRICS_THUMBNAIL_MIN_SIDE, MIN(METRICS_THUMBNAIL_MAX_SIDE, round(size)));
    if (size == _thumbnailSize) {
        return;
    }
    // The item at the top of the view (or the one chosen) stays in view
    NSRange visible = [self visibleItems];
    NSUInteger keep = NSNotFound;
    if ([_selection count] > 0 && NSLocationInRange([_selection firstIndex], visible)) {
        keep = [_selection firstIndex];
    } else if (visible.length > 0) {
        keep = visible.location;
    }
    _thumbnailSize = size;
    [self fitToScrollView];
    if (keep != NSNotFound) {
        NSRect cell = [self cellRectAtIndex:keep];
        [self scrollPoint:NSMakePoint(0, MAX(0, NSMinY(cell) - kPadding / 2))];
    }
}

- (void)setCaptionLines:(NSUInteger)lines
{
    _captionLines = lines;
    [self fitToScrollView];
}

- (void)setShowsRatings:(BOOL)shows
{
    _showsRatings = shows;
    [self fitToScrollView];
}

- (NSRange)itemsInRect:(NSRect)rect
{
    NSUInteger cols = [self columns];
    NSUInteger count = [self count];
    CGFloat h = [self cellHeight];
    NSUInteger firstRow = (NSUInteger)floor(MAX(0, NSMinY(rect) - kPadding / 2) / h);
    NSUInteger lastRow = (NSUInteger)floor(MAX(0, NSMaxY(rect) - kPadding / 2) / h);
    NSUInteger first = MIN(count, firstRow * cols);
    NSUInteger end = MIN(count, (lastRow + 1) * cols);
    return NSMakeRange(first, end - first);
}

- (NSRange)visibleItems
{
    return [self itemsInRect:[self visibleRect]];
}

- (NSUInteger)indexAtPoint:(NSPoint)p
{
    NSRange range = [self itemsInRect:NSMakeRect(p.x, p.y, 1, 1)];
    NSUInteger i;
    for (i = range.location; i < NSMaxRange(range); i++) {
        if (NSPointInRect(p, NSInsetRect([self cellRectAtIndex:i], kPadding / 2, kPadding / 2))) {
            return i;
        }
    }
    return NSNotFound;
}

- (NSRect)windowRectOfItem:(NSUInteger)index
{
    if (index >= [self count]) {
        return NSZeroRect;
    }
    NSRect square = [self pictureSquareInCell:[self cellRectAtIndex:index]];
    NSRect picture = [self pictureRectForSize:[_dataSource gridView:self sizeOfItem:index] inSquare:square];
    return [self convertRect:picture toView:nil];
}

#pragma mark - Drawing

/// S as it is when it fits WIDTH, else the longest start of it that fits
/// with "..." after it.
static NSString *shortened(NSString *s, NSDictionary *attrs, CGFloat width)
{
    if ([s sizeWithAttributes:attrs].width <= width) {
        return s;
    }
    NSUInteger low = 0, high = [s length];
    while (low < high) {
        NSUInteger mid = (low + high + 1) / 2;
        NSString *t = [[s substringToIndex:mid] stringByAppendingString:@"..."];
        if ([t sizeWithAttributes:attrs].width <= width) {
            low = mid;
        } else {
            high = mid - 1;
        }
    }
    return [[s substringToIndex:low] stringByAppendingString:@"..."];
}

- (void)drawText:(NSString *)s font:(NSFont *)font color:(NSColor *)color inRect:(NSRect)r
{
    if ([s length] == 0) {
        return;
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:NSCenterTextAlignment];
    [style setLineBreakMode:NSLineBreakByClipping];
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
                            NSParagraphStyleAttributeName: style};
    // Centered text that truncates its tail loses both ends here, so a
    // long caption is shortened by hand
    [shortened(s, attrs, NSWidth(r)) drawInRect:r withAttributes:attrs];
}

- (void)drawStars:(NSInteger)rating centeredIn:(NSRect)r color:(NSColor *)color
{
    CGFloat side = METRICS_RATING_STAR_SIDE;
    CGFloat gap = 2;
    CGFloat width = rating * side + (rating - 1) * gap;
    CGFloat x = floor(NSMidX(r) - width / 2);
    CGFloat y = floor(NSMidY(r) - side / 2);
    [color set];
    NSInteger i;
    for (i = 0; i < rating; i++) {
        [[PLGlyphs starInRect:NSMakeRect(x + i * (side + gap), y, side, side)] fill];
    }
}

/// A small dark label in the picture's lower right corner, readable on
/// any photo.
- (void)drawBadge:(NSString *)badge inPicture:(NSRect)picture
{
    if ([badge length] == 0) {
        return;
    }
    NSDictionary *attrs = @{NSFontAttributeName: METRICS_FONT_LABEL_BOLD_10,
                            NSForegroundColorAttributeName: [NSColor whiteColor]};
    // Off the picture's corner by half the gap between a control and its label
    CGFloat inset = METRICS_SPACE_8 / 2;
    CGFloat textHeight = ceil([badge sizeWithAttributes:attrs].height);
    CGFloat height = 2 * ceil((textHeight + METRICS_BADGE_VERTICAL_PADDING) / 2);
    // The round ends are half the height; the text stays between them,
    // shortened on a small picture rather than cut off inside a letter
    CGFloat end = height / 2;
    badge = shortened(badge, attrs, NSWidth(picture) - 2 * inset - 2 * end);
    CGFloat width = ceil([badge sizeWithAttributes:attrs].width) + 2 * end;
    // A picture with no room for even one letter shows no badge
    if ([badge isEqual:@"..."] || height + 2 * inset > NSHeight(picture)) {
        return;
    }
    NSRect r = NSMakeRect(NSMaxX(picture) - inset - width, NSMaxY(picture) - inset - height, width, height);
    [[NSColor colorWithCalibratedWhite:0 alpha:0.6] set];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:end yRadius:end] fill];
    [badge drawInRect:NSMakeRect(NSMinX(r) + end, NSMinY(r) + floor((height - textHeight) / 2),
                                 width - 2 * end, textHeight)
       withAttributes:attrs];
}

- (void)drawItem:(NSUInteger)i
{
    NSRect cell = [self cellRectAtIndex:i];
    NSRect square = [self pictureSquareInCell:cell];
    BOOL skimming = i == _skimItem && _skimIndex != NSNotFound;
    NSImage *image;
    NSSize size;
    if (skimming) {
        image = [_dataSource gridView:self imageForItem:i skim:_skimIndex];
        size = [_dataSource gridView:self sizeOfItem:i skim:_skimIndex];
    } else {
        image = [_dataSource gridView:self imageForItem:i];
        size = [_dataSource gridView:self sizeOfItem:i];
    }
    if (image && [image size].width > 0) {
        size = [image size];
    }
    NSRect picture = [self pictureRectForSize:size inSquare:square];
    BOOL chosen = [_selection containsIndex:i];
    if (chosen) {
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(picture, -kRing, -kRing)
                                                             xRadius:kRing yRadius:kRing];
        [[NSColor selectedControlColor] set];
        [ring fill];
    } else {
        // A soft edge lifts the picture off the background
        [[NSColor colorWithCalibratedWhite:0 alpha:0.12] set];
        NSRectFill(NSOffsetRect(NSInsetRect(picture, -1, -1), 0, 1));
    }
    BOOL dim = [_dataSource respondsToSelector:@selector(gridView:dimsItem:)] && [_dataSource gridView:self dimsItem:i];
    if (image) {
        [image drawInRect:picture fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:dim ? 0.4 : 1
           respectFlipped:YES hints:nil];
    } else {
        [[NSColor colorWithCalibratedWhite:0.86 alpha:1] set];
        NSRectFill(picture);
    }
    [[NSColor colorWithCalibratedWhite:0 alpha:0.2] set];
    NSFrameRect(picture);
    if ([_dataSource respondsToSelector:@selector(gridView:badgeOfItem:)]) {
        [self drawBadge:[_dataSource gridView:self badgeOfItem:i] inPicture:picture];
    }

    if (skimming) {
        // Where in the event the pointer is: a thin bar along the bottom
        NSUInteger count = [_dataSource gridView:self skimCountOfItem:i];
        NSRect track = NSMakeRect(NSMinX(picture) + 4, NSMaxY(picture) - 7, NSWidth(picture) - 8, 3);
        [[NSColor colorWithCalibratedWhite:0 alpha:0.45] set];
        NSRectFill(track);
        if (count > 0) {
            CGFloat w = MAX(3, NSWidth(track) / count);
            [[NSColor whiteColor] set];
            NSRectFill(NSMakeRect(NSMinX(track) + (NSWidth(track) - w) * _skimIndex / MAX(1, count - 1),
                                  NSMinY(track), w, NSHeight(track)));
        }
    }

    CGFloat y = NSMaxY(square) + kPadding / 2;
    CGFloat textWidth = NSWidth(cell) - 4;
    NSColor *dark = [NSColor colorWithCalibratedWhite:0.12 alpha:1];
    NSColor *gray = [NSColor colorWithCalibratedWhite:0.42 alpha:1];
    if (_captionLines >= 1 && [_dataSource respondsToSelector:@selector(gridView:titleOfItem:)]) {
        NSString *title = [_dataSource gridView:self titleOfItem:i];
        NSFont *font = _captionLines >= 2 ? METRICS_FONT_SYSTEM_BOLD_11 : METRICS_FONT_SYSTEM_REGULAR_11;
        [self drawText:title font:font color:dark inRect:NSMakeRect(NSMinX(cell) + 2, y, textWidth, kCaptionLine)];
        y += kCaptionLine;
    }
    if (_captionLines >= 2 && [_dataSource respondsToSelector:@selector(gridView:subtitleOfItem:)]) {
        NSString *subtitle = [_dataSource gridView:self subtitleOfItem:i];
        [self drawText:subtitle font:METRICS_FONT_SYSTEM_REGULAR_11 color:gray
                inRect:NSMakeRect(NSMinX(cell) + 2, y, textWidth, kCaptionLine)];
        y += kCaptionLine;
    }
    if (_showsRatings && [_dataSource respondsToSelector:@selector(gridView:ratingOfItem:)]) {
        NSInteger rating = [_dataSource gridView:self ratingOfItem:i];
        if (rating > 0) {
            [self drawStars:rating centeredIn:NSMakeRect(NSMinX(cell), y, NSWidth(cell), kCaptionLine) color:gray];
        }
    }
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor controlBackgroundColor] set];
    NSRectFill(dirty);
    NSUInteger count = [self count];
    if (count == 0 && _emptyMessage) {
        NSRect visible = [self visibleRect];
        NSRect r = NSMakeRect(NSMinX(visible) + METRICS_SPACE_24, NSMidY(visible) - kCaptionLine,
                              NSWidth(visible) - 2 * METRICS_SPACE_24, 2 * kCaptionLine);
        NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
        [style setAlignment:NSCenterTextAlignment];
        [_emptyMessage drawInRect:r withAttributes:@{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
                                                     NSForegroundColorAttributeName: [NSColor grayColor],
                                                     NSParagraphStyleAttributeName: style}];
    }
    NSRange range = [self itemsInRect:dirty];
    NSUInteger i;
    for (i = range.location; i < NSMaxRange(range); i++) {
        if (NSIntersectsRect([self cellRectAtIndex:i], dirty)) {
            [self drawItem:i];
        }
    }
    if (_banding) {
        [[NSColor colorWithCalibratedRed:0.25 green:0.45 blue:0.85 alpha:0.18] set];
        NSRectFillUsingOperation(_band, NSCompositeSourceOver);
        [[NSColor colorWithCalibratedRed:0.25 green:0.45 blue:0.85 alpha:0.8] set];
        NSFrameRect(_band);
    }
    if (_dropHighlight) {
        NSRect visible = NSInsetRect([self visibleRect], 2, 2);
        NSBezierPath *frame = [NSBezierPath bezierPathWithRect:visible];
        [frame setLineWidth:3];
        [[NSColor selectedControlColor] set];
        [frame stroke];
    }
}

#pragma mark - Data

- (void)reloadData
{
    NSUInteger count = [self count];
    [_selection removeIndexesInRange:NSMakeRange(count, NSNotFound - count)];
    // The items may be others now (an event opened): the next move of
    // the pointer skims again
    _skimItem = NSNotFound;
    _skimIndex = NSNotFound;
    [self fitToScrollView];
}

- (void)reloadItems:(NSIndexSet *)items
{
    NSRect visible = [self visibleRect];
    NSUInteger i = [items firstIndex];
    while (i != NSNotFound) {
        if (i < [self count]) {
            NSRect cell = [self cellRectAtIndex:i];
            if (NSIntersectsRect(cell, visible)) {
                [self setNeedsDisplayInRect:cell];
            }
        }
        i = [items indexGreaterThanIndex:i];
    }
}

#pragma mark - Selection

- (void)selectIndexes:(NSIndexSet *)indexes
{
    NSMutableIndexSet *chosen = [indexes mutableCopy] ?: [NSMutableIndexSet indexSet];
    NSUInteger count = [self count];
    [chosen removeIndexesInRange:NSMakeRange(count, NSNotFound - count)];
    if ([chosen isEqualToIndexSet:_selection]) {
        return;
    }
    _selection = chosen;
    _anchor = [chosen count] > 0 ? [chosen firstIndex] : NSNotFound;
    [self setNeedsDisplay:YES];
}

/// A choice made by the person: shown and told.
- (void)choose:(NSIndexSet *)indexes keepAnchor:(BOOL)keepAnchor
{
    NSUInteger anchor = _anchor;
    NSIndexSet *before = [_selection copy];
    [self selectIndexes:indexes];
    if (keepAnchor) {
        _anchor = anchor;
    }
    if (![before isEqualToIndexSet:_selection]
        && [_delegate respondsToSelector:@selector(gridViewSelectionDidChange:)]) {
        [_delegate gridViewSelectionDidChange:self];
    }
}

- (void)scrollItemToVisible:(NSUInteger)index
{
    if (index < [self count]) {
        [self scrollRectToVisible:NSInsetRect([self cellRectAtIndex:index], 0, -kPadding / 2)];
    }
}

- (void)selectAll:(id)sender
{
    [self choose:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [self count])] keepAnchor:NO];
}

#pragma mark - Mouse

- (void)mouseDown:(NSEvent *)event
{
    [[self window] makeFirstResponder:self];
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSUInteger index = [self indexAtPoint:p];
    NSUInteger flags = [event modifierFlags];
    BOOL command = (flags & NSCommandKeyMask) != 0;
    BOOL shift = (flags & NSShiftKeyMask) != 0;
    _pressedItem = NSNotFound;
    if (index == NSNotFound) {
        // A rectangle drawn from here chooses what it touches
        _banding = YES;
        _bandStart = p;
        _band = NSMakeRect(p.x, p.y, 0, 0);
        _selectionBeforeBand = (command || shift) ? [_selection copy] : [NSIndexSet indexSet];
        if (!command && !shift) {
            [self choose:[NSIndexSet indexSet] keepAnchor:NO];
        }
        return;
    }
    if ([event clickCount] == 2) {
        if ([_delegate respondsToSelector:@selector(gridView:openItem:skim:)]) {
            NSUInteger skim = index == _skimItem ? _skimIndex : NSNotFound;
            [_delegate gridView:self openItem:index skim:skim];
        }
        return;
    }
    if (command) {
        NSMutableIndexSet *chosen = [_selection mutableCopy];
        if ([chosen containsIndex:index]) {
            [chosen removeIndex:index];
        } else {
            [chosen addIndex:index];
        }
        [self choose:chosen keepAnchor:NO];
        _anchor = index;
        return;
    }
    if (shift && _anchor != NSNotFound) {
        NSUInteger from = MIN(_anchor, index);
        [self choose:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(from, MAX(_anchor, index) - from + 1)]
          keepAnchor:YES];
        return;
    }
    if (![_selection containsIndex:index]) {
        [self choose:[NSIndexSet indexSetWithIndex:index] keepAnchor:NO];
    }
    // The click may become a drag of what is chosen
    _pressedItem = index;
    _pressPoint = p;
    _pressEvent = event;
}

- (void)mouseDragged:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    if (_banding) {
        [self autoscroll:event];
        p = [self convertPoint:[event locationInWindow] fromView:nil];
        NSRect old = _band;
        _band = NSMakeRect(MIN(p.x, _bandStart.x), MIN(p.y, _bandStart.y), fabs(p.x - _bandStart.x),
                           fabs(p.y - _bandStart.y));
        NSMutableIndexSet *chosen = [_selectionBeforeBand mutableCopy];
        NSRange range = [self itemsInRect:_band];
        NSUInteger i;
        for (i = range.location; i < NSMaxRange(range); i++) {
            NSRect square = [self pictureSquareInCell:[self cellRectAtIndex:i]];
            if (NSIntersectsRect(square, _band)) {
                [chosen addIndex:i];
            }
        }
        [self choose:chosen keepAnchor:NO];
        [self setNeedsDisplayInRect:NSInsetRect(NSUnionRect(old, _band), -2, -2)];
        return;
    }
    if (_pressedItem != NSNotFound && hypot(p.x - _pressPoint.x, p.y - _pressPoint.y) > kDragDistance) {
        [self startDragWithEvent:_pressEvent];
        _pressedItem = NSNotFound;
    }
}

- (void)mouseUp:(NSEvent *)event
{
    if (_banding) {
        _banding = NO;
        [self setNeedsDisplay:YES];
        return;
    }
    // A plain click on one of several chosen items chooses it alone
    NSUInteger flags = [event modifierFlags];
    if (_pressedItem != NSNotFound && [_selection count] > 1 && !(flags & (NSCommandKeyMask | NSShiftKeyMask))) {
        [self choose:[NSIndexSet indexSetWithIndex:_pressedItem] keepAnchor:NO];
    }
    _pressedItem = NSNotFound;
}

- (void)startDragWithEvent:(NSEvent *)event
{
    NSArray *ids = nil;
    if ([_delegate respondsToSelector:@selector(gridView:photoIDsForItems:)]) {
        ids = [_delegate gridView:self photoIDsForItems:_selection];
    }
    if ([ids count] == 0) {
        return;
    }
    NSArray *files = nil;
    if ([_delegate respondsToSelector:@selector(gridView:filesForItems:)]) {
        files = [_delegate gridView:self filesForItems:_selection];
    }
    NSPasteboard *pb = [NSPasteboard pasteboardWithName:NSDragPboard];
    NSMutableArray *types = [NSMutableArray arrayWithObject:PLPhotoIDsPboardType];
    if ([files count] > 0) {
        [types addObject:NSFilenamesPboardType];
    }
    [pb declareTypes:types owner:nil];
    [pb setPropertyList:ids forType:PLPhotoIDsPboardType];
    if ([files count] > 0) {
        [pb setPropertyList:files forType:NSFilenamesPboardType];
    }
    // The picture under the pointer, small, stands for all of them
    NSUInteger index = [_selection containsIndex:_pressedItem] ? _pressedItem : [_selection firstIndex];
    NSImage *thumb = [_dataSource gridView:self imageForItem:index];
    CGFloat side = 64;
    NSImage *drag = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
    [drag lockFocus];
    if (thumb) {
        NSRect fit = [self pictureRectForSize:[thumb size] inSquare:NSMakeRect(0, 0, side, side)];
        [thumb drawInRect:fit fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:0.8];
    }
    if ([ids count] > 1) {
        NSString *count = [NSString stringWithFormat:@"%lu", (unsigned long)[ids count]];
        NSDictionary *attrs = @{NSFontAttributeName: METRICS_FONT_SYSTEM_BOLD_11,
                                NSForegroundColorAttributeName: [NSColor whiteColor]};
        NSSize s = [count sizeWithAttributes:attrs];
        NSRect badge = NSMakeRect(side - s.width - 12, side - 18, s.width + 10, 16);
        [[NSColor colorWithCalibratedRed:0.85 green:0.2 blue:0.15 alpha:1] set];
        [[NSBezierPath bezierPathWithRoundedRect:badge xRadius:8 yRadius:8] fill];
        [count drawAtPoint:NSMakePoint(NSMinX(badge) + 5, NSMinY(badge) + 1) withAttributes:attrs];
    }
    [drag unlockFocus];
    NSPoint at = [self convertPoint:[event locationInWindow] fromView:nil];
    at = NSMakePoint(at.x - side / 2, at.y + side / 2);
    [self dragImage:drag at:at offset:NSZeroSize event:event pasteboard:pb source:self slideBack:YES];
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
    return local ? NSDragOperationCopy | NSDragOperationGeneric : NSDragOperationCopy;
}

#pragma mark - Skimming

- (void)updateTracking
{
    if (_trackingTag) {
        [self removeTrackingRect:_trackingTag];
        _trackingTag = 0;
    }
    if ([self window]) {
        _trackingTag = [self addTrackingRect:[self bounds] owner:self userData:NULL assumeInside:NO];
    }
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [self updateTracking];
}

- (void)setSkimItem:(NSUInteger)item index:(NSUInteger)index
{
    if (item == _skimItem && index == _skimIndex) {
        return;
    }
    if (_skimItem != NSNotFound && _skimItem < [self count]) {
        [self setNeedsDisplayInRect:[self cellRectAtIndex:_skimItem]];
    }
    _skimItem = item;
    _skimIndex = index;
    if (item != NSNotFound) {
        [self setNeedsDisplayInRect:[self cellRectAtIndex:item]];
    }
}

- (void)mouseMoved:(NSEvent *)event
{
    if (![_dataSource respondsToSelector:@selector(gridView:skimCountOfItem:)]) {
        return;
    }
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSUInteger index = [self indexAtPoint:p];
    if (index == NSNotFound) {
        [self setSkimItem:NSNotFound index:NSNotFound];
        return;
    }
    NSRect square = [self pictureSquareInCell:[self cellRectAtIndex:index]];
    NSUInteger count = [_dataSource gridView:self skimCountOfItem:index];
    if (count < 2 || !NSPointInRect(p, square)) {
        [self setSkimItem:NSNotFound index:NSNotFound];
        return;
    }
    CGFloat fraction = (p.x - NSMinX(square)) / MAX(1, NSWidth(square));
    NSUInteger skim = MIN(count - 1, (NSUInteger)floor(MAX(0, fraction) * count));
    [self setSkimItem:index index:skim];
}

- (void)mouseExited:(NSEvent *)event
{
    [self setSkimItem:NSNotFound index:NSNotFound];
}

#pragma mark - Keys

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    NSUInteger count = [self count];
    if (c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) {
        if ([_selection count] > 0 && [_delegate respondsToSelector:@selector(gridViewDeleteSelection:)]) {
            [_delegate gridViewDeleteSelection:self];
        }
        return;
    }
    if (count == 0) {
        [super keyDown:event];
        return;
    }
    NSUInteger cols = [self columns];
    BOOL none = [_selection count] == 0;
    NSUInteger i = none ? 0 : (_anchor != NSNotFound && [_selection containsIndex:_anchor] ? _anchor
                                                                                          : [_selection lastIndex]);
    NSUInteger next = i;
    switch (c) {
    case NSLeftArrowFunctionKey:
        next = i > 0 ? i - 1 : 0;
        break;
    case NSRightArrowFunctionKey:
        next = none ? 0 : MIN(count - 1, i + 1);
        break;
    case NSUpArrowFunctionKey:
        next = i >= cols ? i - cols : i;
        break;
    case NSDownArrowFunctionKey:
        next = none ? 0 : MIN(count - 1, i + cols);
        break;
    case NSHomeFunctionKey:
        next = 0;
        break;
    case NSEndFunctionKey:
        next = count - 1;
        break;
    case NSCarriageReturnCharacter:
    case NSEnterCharacter:
    case ' ':
        if (!none && [_delegate respondsToSelector:@selector(gridView:openItem:skim:)]) {
            [_delegate gridView:self openItem:i skim:NSNotFound];
        }
        return;
    default:
        [super keyDown:event];
        return;
    }
    if ([event modifierFlags] & NSShiftKeyMask && _anchor != NSNotFound) {
        // Extends from where the range started; the anchor stays there
        NSUInteger anchor = _anchor;
        NSUInteger from = MIN(anchor, next);
        [self choose:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(from, MAX(anchor, next) - from + 1)]
          keepAnchor:YES];
    } else {
        [self choose:[NSIndexSet indexSetWithIndex:next] keepAnchor:NO];
    }
    [self scrollItemToVisible:next];
}

#pragma mark - Dropping files

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
    if ([info draggingSource] == self || ![_delegate respondsToSelector:@selector(gridView:importFiles:)]) {
        return NSDragOperationNone;
    }
    _dropHighlight = YES;
    [self setNeedsDisplay:YES];
    return NSDragOperationCopy;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
    return _dropHighlight ? NSDragOperationCopy : NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
    _dropHighlight = NO;
    [self setNeedsDisplay:YES];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
    _dropHighlight = NO;
    [self setNeedsDisplay:YES];
    NSArray *files = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
    if ([files count] == 0 || [info draggingSource] == self) {
        return NO;
    }
    return [_delegate gridView:self importFiles:files];
}

@end
