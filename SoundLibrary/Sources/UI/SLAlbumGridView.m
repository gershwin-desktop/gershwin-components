/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLAlbumGridView.h"
#import "SLSongList.h"

static const CGFloat kCover = 132.0;
static const CGFloat kCellWidth = 156.0;
static const CGFloat kCellHeight = 186.0;
static const CGFloat kMargin = 12.0;

@implementation SLAlbumGridView

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _selectedIndex = NSNotFound;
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

- (NSUInteger)columns
{
    CGFloat width = NSWidth([[self enclosingScrollView] contentView].bounds);
    return MAX((NSUInteger)1, (NSUInteger)((width - kMargin) / kCellWidth));
}

- (void)updateSize
{
    NSScrollView *scroll = [self enclosingScrollView];
    NSSize visible = [[scroll contentView] bounds].size;
    NSUInteger rows = ([_albums count] + [self columns] - 1) / [self columns];
    CGFloat height = MAX(visible.height, kMargin + rows * kCellHeight);
    [self setFrameSize:NSMakeSize(visible.width, height)];
}

- (void)setAlbums:(NSArray *)albums
{
    _albums = [albums copy];
    if (_selectedIndex != NSNotFound && _selectedIndex >= [_albums count]) {
        _selectedIndex = NSNotFound;
    }
    [self updateSize];
    [self setNeedsDisplay:YES];
}

- (void)resizeWithOldSuperviewSize:(NSSize)size
{
    [super resizeWithOldSuperviewSize:size];
    [self updateSize];
}

- (NSRect)cellRectAtIndex:(NSUInteger)index
{
    NSUInteger cols = [self columns];
    CGFloat spare = NSWidth([self bounds]) - kMargin - cols * kCellWidth;
    CGFloat left = kMargin / 2 + MAX(0, spare / 2);
    return NSMakeRect(left + (index % cols) * kCellWidth, kMargin + (index / cols) * kCellHeight,
                      kCellWidth, kCellHeight);
}

- (NSUInteger)indexAtPoint:(NSPoint)p
{
    NSUInteger i;
    for (i = 0; i < [_albums count]; i++) {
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
    [style setLineBreakMode:NSLineBreakByTruncatingTail];
    [s drawInRect:r withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
                                     NSParagraphStyleAttributeName: style}];
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor controlBackgroundColor] set];
    NSRectFill(dirty);
    if ([_albums count] == 0 && _emptyMessage) {
        NSRect visible = [self visibleRect];
        [self drawString:_emptyMessage font:[NSFont systemFontOfSize:13] color:[NSColor grayColor]
                  inRect:NSMakeRect(NSMinX(visible) + 20, NSMidY(visible) - 20, NSWidth(visible) - 40, 40)];
        return;
    }
    NSUInteger i;
    for (i = 0; i < [_albums count]; i++) {
        NSRect cell = [self cellRectAtIndex:i];
        if (!NSIntersectsRect(cell, dirty)) {
            continue;
        }
        SLAlbum *album = _albums[i];
        NSRect cover = NSMakeRect(NSMidX(cell) - kCover / 2, NSMinY(cell) + 6, kCover, kCover);
        if (i == _selectedIndex) {
            [[NSColor selectedControlColor] set];
            NSBezierPath *hl = [NSBezierPath bezierPath];
            [hl appendBezierPathWithRoundedRect:NSInsetRect(cell, 3, 0) xRadius:6 yRadius:6];
            [hl fill];
        }
        NSImage *image = [_delegate albumGridView:self imageForAlbumAtIndex:i];
        [image drawInRect:cover fromRect:NSZeroRect operation:NSCompositeSourceOver
                 fraction:1 respectFlipped:YES hints:nil];
        [[NSColor colorWithCalibratedWhite:0 alpha:0.25] set];
        NSFrameRect(cover);
        NSString *title = [album.title length] > 0 ? album.title : @"Unknown Album";
        NSString *artist = [album.artist length] > 0 ? album.artist : @"Unknown Artist";
        [self drawString:title font:[NSFont boldSystemFontOfSize:11] color:[NSColor blackColor]
                  inRect:NSMakeRect(NSMinX(cell) + 4, NSMaxY(cover) + 5, kCellWidth - 8, 15)];
        [self drawString:artist font:[NSFont systemFontOfSize:11] color:[NSColor darkGrayColor]
                  inRect:NSMakeRect(NSMinX(cell) + 4, NSMaxY(cover) + 20, kCellWidth - 8, 15)];
    }
}

- (void)selectIndex:(NSUInteger)index
{
    if (index == _selectedIndex) {
        return;
    }
    _selectedIndex = index;
    [self setNeedsDisplay:YES];
    [self scrollSelectionToVisible];
    if (index != NSNotFound && [_delegate respondsToSelector:@selector(albumGridView:didSelectAlbumAtIndex:)]) {
        [_delegate albumGridView:self didSelectAlbumAtIndex:index];
    }
}

- (void)scrollSelectionToVisible
{
    if (_selectedIndex != NSNotFound && _selectedIndex < [_albums count]) {
        [self scrollRectToVisible:[self cellRectAtIndex:_selectedIndex]];
    }
}

- (void)mouseDown:(NSEvent *)event
{
    [[self window] makeFirstResponder:self];
    NSUInteger index = [self indexAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
    [self selectIndex:index];
    if ([event clickCount] == 2 && index != NSNotFound
        && [_delegate respondsToSelector:@selector(albumGridView:playAlbumAtIndex:)]) {
        [_delegate albumGridView:self playAlbumAtIndex:index];
    }
}

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    NSUInteger count = [_albums count];
    if (count == 0) {
        [super keyDown:event];
        return;
    }
    NSUInteger cols = [self columns];
    NSUInteger i = _selectedIndex == NSNotFound ? 0 : _selectedIndex;
    switch (c) {
    case NSLeftArrowFunctionKey:
        [self selectIndex:i > 0 ? i - 1 : 0];
        return;
    case NSRightArrowFunctionKey:
        [self selectIndex:MIN(count - 1, _selectedIndex == NSNotFound ? 0 : i + 1)];
        return;
    case NSUpArrowFunctionKey:
        [self selectIndex:i >= cols ? i - cols : i];
        return;
    case NSDownArrowFunctionKey:
        [self selectIndex:MIN(count - 1, i + cols)];
        return;
    case NSCarriageReturnCharacter:
    case NSEnterCharacter:
        if (_selectedIndex != NSNotFound && [_delegate respondsToSelector:@selector(albumGridView:playAlbumAtIndex:)]) {
            [_delegate albumGridView:self playAlbumAtIndex:_selectedIndex];
        }
        return;
    default:
        [super keyDown:event];
    }
}

@end
