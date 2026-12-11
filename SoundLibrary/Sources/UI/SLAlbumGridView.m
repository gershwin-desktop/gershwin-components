/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLAlbumGridView.h"
#import "SLLayout.h"
#import "SLCovers.h"
#import "SLPrintout.h"
#include <math.h>

static const CGFloat kCover = 132.0;
static const CGFloat kCellWidth = 156.0;
static const CGFloat kCellHeight = 186.0;
static const CGFloat kMargin = 12.0;
static const CGFloat kBadgeHeight = 18.0;

@implementation SLAlbumGridView
{
    NSMutableIndexSet *_selection;
    NSUInteger _anchor;     // where a Shift click extends from
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _selection = [NSMutableIndexSet indexSet];
        _anchor = NSNotFound;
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

- (NSUInteger)selectedIndex
{
    return [_selection count] > 0 ? [_selection firstIndex] : NSNotFound;
}

- (NSIndexSet *)selectedIndexes
{
    return [_selection copy];
}

- (NSUInteger)columns
{
    CGFloat width = NSWidth([[self enclosingScrollView] contentView].bounds);
    return MAX((NSUInteger)1, (NSUInteger)((width - kMargin) / kCellWidth));
}

- (void)fitToScrollView
{
    NSScrollView *scroll = [self enclosingScrollView];
    NSSize visible = [[scroll contentView] bounds].size;
    NSUInteger rows = ([_items count] + [self columns] - 1) / [self columns];
    CGFloat height = MAX(visible.height, kMargin + rows * kCellHeight);
    [self setFrameSize:NSMakeSize(visible.width, height)];
}

- (void)setItems:(NSArray *)items
{
    _items = [items copy];
    [_selection removeIndexesInRange:NSMakeRange([_items count], NSNotFound - [_items count])];
    [self fitToScrollView];
    [self setNeedsDisplay:YES];
}

- (void)resizeWithOldSuperviewSize:(NSSize)size
{
    [super resizeWithOldSuperviewSize:size];
    [self fitToScrollView];
}

- (NSRect)cellRectAtIndex:(NSUInteger)index
{
    NSUInteger cols = [self columns];
    CGFloat spare = NSWidth([self bounds]) - kMargin - cols * kCellWidth;
    CGFloat left = kMargin / 2 + MAX(0, spare / 2);
    return NSMakeRect(left + (index % cols) * kCellWidth, kMargin + (index / cols) * kCellHeight,
                      kCellWidth, kCellHeight);
}

/// The items whose rows RECT touches: drawing and loading need no others.
- (NSRange)itemsInRect:(NSRect)rect
{
    NSUInteger cols = [self columns];
    NSUInteger count = [_items count];
    CGFloat top = MAX(0, NSMinY(rect) - kMargin);
    NSUInteger firstRow = (NSUInteger)floor(top / kCellHeight);
    NSUInteger lastRow = (NSUInteger)floor(MAX(0, NSMaxY(rect) - kMargin) / kCellHeight);
    NSUInteger first = MIN(count, firstRow * cols);
    NSUInteger end = MIN(count, (lastRow + 1) * cols);
    return NSMakeRange(first, end - first);
}

- (NSUInteger)indexAtPoint:(NSPoint)p
{
    NSRange range = [self itemsInRect:NSMakeRect(p.x, p.y, 1, 1)];
    NSUInteger i;
    for (i = range.location; i < NSMaxRange(range); i++) {
        if (NSPointInRect(p, [self cellRectAtIndex:i])) {
            return i;
        }
    }
    return NSNotFound;
}

- (void)drawString:(NSString *)s font:(NSFont *)font color:(NSColor *)color inRect:(NSRect)r
{
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:NSCenterTextAlignment];
    [style setLineBreakMode:NSLineBreakByClipping];
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
                            NSParagraphStyleAttributeName: style};
    // Centered text that truncates its tail loses both ends here, so a
    // long caption is cut by hand to the longest start that fits
    if (s != nil && [s sizeWithAttributes:attrs].width > NSWidth(r)) {
        NSUInteger low = 1, high = [s length];
        while (low < high) {
            NSUInteger mid = (low + high + 1) / 2;
            if ([SLPrintoutFit(s, mid) sizeWithAttributes:attrs].width <= NSWidth(r)) {
                low = mid;
            } else {
                high = mid - 1;
            }
        }
        s = SLPrintoutFit(s, low);
    }
    [s drawInRect:r withAttributes:attrs];
}

// A count in a pill on the cover's top right corner, as the source
// list of the classic jukebox showed unplayed episodes
- (void)drawBadge:(NSString *)badge onCover:(NSRect)cover
{
    NSFont *font = METRICS_FONT_SYSTEM_BOLD_11;
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor whiteColor]};
    CGFloat textWidth = [badge sizeWithAttributes:attrs].width;
    CGFloat width = MAX(kBadgeHeight, ceil(textWidth) + 12);
    NSRect pill = NSMakeRect(NSMaxX(cover) - width + 4, NSMinY(cover) - 4, width, kBadgeHeight);
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path appendBezierPathWithRoundedRect:pill xRadius:kBadgeHeight / 2 yRadius:kBadgeHeight / 2];
    [[NSColor colorWithCalibratedRed:0.30 green:0.45 blue:0.78 alpha:1] set];
    [path fill];
    [[NSColor whiteColor] set];
    [path setLineWidth:1.5];
    [path stroke];
    [badge drawAtPoint:NSMakePoint(NSMidX(pill) - textWidth / 2, NSMinY(pill) + 2) withAttributes:attrs];
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor controlBackgroundColor] set];
    NSRectFill(dirty);
    if ([_items count] == 0 && _emptyMessage) {
        NSRect visible = [self visibleRect];
        [self drawString:_emptyMessage font:METRICS_FONT_SYSTEM_REGULAR_13 color:[NSColor grayColor]
                  inRect:NSMakeRect(NSMinX(visible) + 20, NSMidY(visible) - 20, NSWidth(visible) - 40, 40)];
        return;
    }
    NSRange range = [self itemsInRect:dirty];
    if (range.length > 0 && [_delegate respondsToSelector:@selector(albumGridView:willShowItemsInRange:)]) {
        [_delegate albumGridView:self willShowItemsInRange:range];
    }
    NSUInteger i;
    for (i = range.location; i < NSMaxRange(range); i++) {
        NSRect cell = [self cellRectAtIndex:i];
        if (!NSIntersectsRect(cell, dirty)) {
            continue;
        }
        SLCoverItem *item = _items[i];
        NSRect cover = NSMakeRect(NSMidX(cell) - kCover / 2, NSMinY(cell) + 6, kCover, kCover);
        if ([_selection containsIndex:i]) {
            [[NSColor selectedControlColor] set];
            NSBezierPath *hl = [NSBezierPath bezierPath];
            [hl appendBezierPathWithRoundedRect:NSInsetRect(cell, 3, 0) xRadius:6 yRadius:6];
            [hl fill];
        }
        NSImage *image = [_delegate albumGridView:self imageForAlbumAtIndex:i];
        if (image) {
            // Square art fills the cover; other shapes are fitted inside it
            NSSize size = [image size];
            NSRect fit = cover;
            if (size.width > 0 && size.height > 0 && fabs(size.width - size.height) > 1) {
                CGFloat scale = MIN(kCover / size.width, kCover / size.height);
                fit = NSMakeRect(NSMidX(cover) - size.width * scale / 2, NSMaxY(cover) - size.height * scale,
                                 size.width * scale, size.height * scale);
            }
            [image drawInRect:fit fromRect:NSZeroRect operation:NSCompositeSourceOver
                     fraction:1 respectFlipped:YES hints:nil];
            [[NSColor colorWithCalibratedWhite:0 alpha:0.25] set];
            NSFrameRect(fit);
        }
        // On the selection's color the captions read in white
        BOOL chosen = [_selection containsIndex:i];
        [self drawString:item.title ?: @"" font:METRICS_FONT_SYSTEM_BOLD_11
                   color:chosen ? [NSColor whiteColor] : [NSColor blackColor]
                  inRect:NSMakeRect(NSMinX(cell) + 4, NSMaxY(cover) + 5, kCellWidth - 8, 15)];
        [self drawString:item.subtitle ?: @"" font:METRICS_FONT_SYSTEM_REGULAR_11
                   color:chosen ? [NSColor colorWithCalibratedWhite:0.92 alpha:1] : [NSColor darkGrayColor]
                  inRect:NSMakeRect(NSMinX(cell) + 4, NSMaxY(cover) + 20, kCellWidth - 8, 15)];
        if ([item.badge length] > 0) {
            [self drawBadge:item.badge onCover:cover];
        }
    }
}

- (void)reloadItemAtIndex:(NSUInteger)index
{
    if (index < [_items count]) {
        [self setNeedsDisplayInRect:NSInsetRect([self cellRectAtIndex:index], 0, -6)];
    }
}

- (void)selectIndexes:(NSIndexSet *)indexes
{
    NSMutableIndexSet *chosen = [indexes mutableCopy] ?: [NSMutableIndexSet indexSet];
    [chosen removeIndexesInRange:NSMakeRange([_items count], NSNotFound - [_items count])];
    if (!_allowsMultipleSelection && [chosen count] > 1) {
        chosen = [NSMutableIndexSet indexSetWithIndex:[chosen firstIndex]];
    }
    if ([chosen isEqualToIndexSet:_selection]) {
        return;
    }
    _selection = chosen;
    _anchor = [chosen count] > 0 ? [chosen firstIndex] : NSNotFound;
    [self setNeedsDisplay:YES];
}

/// A choice made by the listener: shown, scrolled to and told.
- (void)chooseIndexes:(NSIndexSet *)indexes
{
    NSUInteger anchor = _anchor;
    NSIndexSet *before = [_selection copy];
    [self selectIndexes:indexes];
    if ([indexes count] > 1) {
        // Extending keeps where the extension started
        _anchor = anchor;
    }
    [self scrollSelectionToVisible];
    if (![before isEqualToIndexSet:_selection]
        && [_delegate respondsToSelector:@selector(albumGridViewSelectionDidChange:)]) {
        [_delegate albumGridViewSelectionDidChange:self];
    }
}

- (void)scrollSelectionToVisible
{
    NSUInteger i = _anchor != NSNotFound && [_selection containsIndex:_anchor] ? _anchor : [self selectedIndex];
    if (i != NSNotFound && i < [_items count]) {
        [self scrollRectToVisible:[self cellRectAtIndex:i]];
    }
}

- (void)mouseDown:(NSEvent *)event
{
    [[self window] makeFirstResponder:self];
    NSUInteger index = [self indexAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
    NSUInteger flags = [event modifierFlags];
    if (index == NSNotFound) {
        [self chooseIndexes:[NSIndexSet indexSet]];
        return;
    }
    if (_allowsMultipleSelection && (flags & NSCommandKeyMask)) {
        NSMutableIndexSet *chosen = [_selection mutableCopy];
        if ([chosen containsIndex:index]) {
            [chosen removeIndex:index];
        } else {
            [chosen addIndex:index];
        }
        [self chooseIndexes:chosen];
        return;
    }
    if (_allowsMultipleSelection && (flags & NSShiftKeyMask) && _anchor != NSNotFound) {
        NSUInteger from = MIN(_anchor, index);
        [self chooseIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(from, MAX(_anchor, index) - from + 1)]];
        return;
    }
    [self chooseIndexes:[NSIndexSet indexSetWithIndex:index]];
    if ([event clickCount] == 2 && [_delegate respondsToSelector:@selector(albumGridView:playAlbumAtIndex:)]) {
        [_delegate albumGridView:self playAlbumAtIndex:index];
    }
}

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    NSUInteger count = [_items count];
    if (count == 0) {
        [super keyDown:event];
        return;
    }
    NSUInteger cols = [self columns];
    BOOL none = [_selection count] == 0;
    NSUInteger i = none ? 0 : (_anchor != NSNotFound ? _anchor : [self selectedIndex]);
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
    case NSCarriageReturnCharacter:
    case NSEnterCharacter:
        if (!none && [_delegate respondsToSelector:@selector(albumGridViewPlaySelection:)]) {
            [_delegate albumGridViewPlaySelection:self];
        }
        return;
    default:
        [super keyDown:event];
        return;
    }
    [self chooseIndexes:[NSIndexSet indexSetWithIndex:next]];
}

@end
