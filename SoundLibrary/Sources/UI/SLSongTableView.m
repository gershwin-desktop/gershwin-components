/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLSongTableView.h"
#import "SLGlyphs.h"
#include <math.h>

static const CGFloat kStarSide = 10.0;
static const CGFloat kStarGap = 2.0;
static const CGFloat kStarsLeft = 4.0;

@implementation SLSongTableView

// The menu is about the row clicked: it is selected first, unless it is
// one of several chosen already
- (NSMenu *)menuForEvent:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSInteger row = [self rowAtPoint:p];
    if (row >= 0 && ![self isRowSelected:row]) {
        [self selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
    }
    return [super menuForEvent:event];
}

- (void)drawRect:(NSRect)rect
{
    [super drawRect:rect];
    if ([self numberOfRows] > 0 || [_emptyMessage length] == 0) {
        return;
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:NSCenterTextAlignment];
    NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:13],
                            NSForegroundColorAttributeName: [NSColor grayColor],
                            NSParagraphStyleAttributeName: style};
    NSRect visible = [self visibleRect];
    NSSize size = [_emptyMessage boundingRectWithSize:NSMakeSize(NSWidth(visible) - 40, 1000)
                                              options:NSStringDrawingUsesLineFragmentOrigin
                                           attributes:attrs].size;
    NSRect box = NSMakeRect(NSMinX(visible) + 20, NSMidY(visible) - size.height / 2,
                            NSWidth(visible) - 40, size.height + 4);
    [_emptyMessage drawInRect:box withAttributes:attrs];
}

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    if ((c == NSCarriageReturnCharacter || c == NSEnterCharacter || c == '\r')
        && [_actions respondsToSelector:@selector(songTableViewPlaySelection:)]) {
        [_actions songTableViewPlaySelection:self];
        return;
    }
    if ((c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey)
        && [_actions respondsToSelector:@selector(songTableViewDeleteSelection:)]) {
        [_actions songTableViewDeleteSelection:self];
        return;
    }
    if (c == ' ' && [_actions respondsToSelector:@selector(songTableViewTogglePlay:)]) {
        [_actions songTableViewTogglePlay:self];
        return;
    }
    [super keyDown:event];
}

- (void)mouseDown:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSInteger row = [self rowAtPoint:p];
    NSInteger column = [self columnAtPoint:p];
    if (row >= 0 && column >= 0 && _ratingColumnIdentifier && [event clickCount] == 1
        && [[[[self tableColumns] objectAtIndex:column] identifier] isEqual:_ratingColumnIdentifier]
        && [self isRowSelected:row]
        && [_actions respondsToSelector:@selector(songTableView:setStars:forRow:)]) {
        // Stars are set on a song already chosen, so a click that only
        // selects a row does not rate it by accident
        NSRect cell = [self frameOfCellAtColumn:column row:row];
        NSInteger stars = [SLRatingCell starsForClickAt:p.x - NSMinX(cell) width:NSWidth(cell)];
        [_actions songTableView:self setStars:stars forRow:row];
        return;
    }
    [super mouseDown:event];
}

@end

@implementation SLRatingCell

+ (NSInteger)starsForClickAt:(CGFloat)x width:(CGFloat)width
{
    CGFloat offset = x - kStarsLeft;
    if (offset < kStarSide * 0.4) {
        return 0;
    }
    NSInteger stars = (NSInteger)ceil(offset / (kStarSide + kStarGap));
    return MAX(0, MIN(5, stars));
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    NSInteger stars = [[self objectValue] integerValue];
    BOOL selected = [self isHighlighted];
    NSColor *color = selected ? [NSColor colorWithCalibratedWhite:0.12 alpha:1]
                              : [NSColor colorWithCalibratedWhite:0.25 alpha:1];
    [color set];
    NSInteger i;
    CGFloat y = NSMidY(frame) - kStarSide / 2;
    for (i = 0; i < 5; i++) {
        NSRect r = NSMakeRect(NSMinX(frame) + kStarsLeft + i * (kStarSide + kStarGap), y,
                              kStarSide, kStarSide);
        if (i < stars) {
            NSBezierPath *star = [SLGlyphs starInRect:r];
            if ([view isFlipped]) {
                NSAffineTransform *flip = [NSAffineTransform transform];
                [flip translateXBy:0 yBy:NSMidY(r)];
                [flip scaleXBy:1 yBy:-1];
                [flip translateXBy:0 yBy:-NSMidY(r)];
                star = [flip transformBezierPath:star];
            }
            [star fill];
        } else if (selected) {
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMidX(r) - 1.5, NSMidY(r) - 1.5, 3, 3)] fill];
        }
    }
}

@end
