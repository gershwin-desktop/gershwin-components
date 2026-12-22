/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLImageTextCell.h"
#import "AppearanceMetrics.h"

static const CGFloat kImageSide = 16.0;
static const CGFloat kGap = 4.0;
static const CGFloat kBadgeHeight = 14.0;
// The badge's own room: from the cell's right edge, and around its number
static const CGFloat kBadgeInset = 2.0;

@implementation SLImageTextCell

- (id)copyWithZone:(NSZone *)zone
{
    SLImageTextCell *copy = [super copyWithZone:zone];
    // NSCell copies bytes: the copy holds the pointer without owning it.
    // Clearing it through ARC would release the original's image, so the
    // slot is cleared without a release and the reference taken anew.
    memset((void *)&copy->_image, 0, sizeof(id));
    memset((void *)&copy->_badge, 0, sizeof(id));
    copy.image = _image;
    copy.badge = _badge;
    return copy;
}

- (NSDictionary *)badgeAttributes
{
    // The emphasized label font, where little room is left
    return @{NSFontAttributeName: METRICS_FONT_LABEL_BOLD_10,
             NSForegroundColorAttributeName: [NSColor whiteColor]};
}

- (CGFloat)badgeWidth
{
    if ([_badge length] == 0) {
        return 0;
    }
    return MAX(kBadgeHeight, ceil([_badge sizeWithAttributes:[self badgeAttributes]].width) + 2 * kGap + kBadgeInset);
}

- (NSRect)textFrameFor:(NSRect)frame
{
    CGFloat badge = [self badgeWidth];
    if (badge > 0) {
        frame.size.width -= badge + kGap;
    }
    if (_image == nil) {
        return frame;
    }
    frame.origin.x += kImageSide + kGap;
    frame.size.width -= kImageSide + kGap;
    return frame;
}

- (void)drawBadgeInFrame:(NSRect)frame
{
    CGFloat width = [self badgeWidth];
    NSRect pill = NSMakeRect(NSMaxX(frame) - width - kBadgeInset, floor(NSMidY(frame) - kBadgeHeight / 2), width, kBadgeHeight);
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path appendBezierPathWithRoundedRect:pill xRadius:kBadgeHeight / 2 yRadius:kBadgeHeight / 2];
    // On a chosen row the pill turns white with the selection's blue text
    BOOL chosen = [self isHighlighted];
    [(chosen ? [NSColor whiteColor] : [NSColor colorWithCalibratedRed:0.52 green:0.58 blue:0.68 alpha:1]) setFill];
    [path fill];
    NSMutableDictionary *attrs = [[self badgeAttributes] mutableCopy];
    if (chosen) {
        attrs[NSForegroundColorAttributeName] = [NSColor colorWithCalibratedRed:0.2 green:0.4 blue:0.75 alpha:1];
    }
    NSSize size = [_badge sizeWithAttributes:attrs];
    [_badge drawAtPoint:NSMakePoint(NSMidX(pill) - size.width / 2, NSMidY(pill) - size.height / 2)
         withAttributes:attrs];
}

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
    if (_image) {
        NSRect r = NSMakeRect(NSMinX(frame) + 1, NSMidY(frame) - kImageSide / 2, kImageSide, kImageSide);
        [_image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1
            respectFlipped:YES hints:nil];
    }
    if ([_badge length] > 0) {
        [self drawBadgeInFrame:frame];
    }
    [super drawWithFrame:[self textFrameFor:frame] inView:view];
}

- (void)editWithFrame:(NSRect)frame inView:(NSView *)view editor:(NSText *)editor
             delegate:(id)delegate event:(NSEvent *)event
{
    [super editWithFrame:[self textFrameFor:frame] inView:view editor:editor delegate:delegate event:event];
}

- (void)selectWithFrame:(NSRect)frame inView:(NSView *)view editor:(NSText *)editor
               delegate:(id)delegate start:(NSInteger)start length:(NSInteger)length
{
    [super selectWithFrame:[self textFrameFor:frame] inView:view editor:editor delegate:delegate
                     start:start length:length];
}

@end
