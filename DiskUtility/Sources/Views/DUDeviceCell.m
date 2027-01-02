/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUDeviceCell.h"

static const CGFloat DUDeviceIconSize = 16.0;
static const CGFloat DUDeviceIconGap = 4.0;

@implementation DUDeviceCell

- (id)copyWithZone:(NSZone *)zone
{
    DUDeviceCell *copy = [super copyWithZone:zone];
    // NSCell copies its instance variables bit by bit, so the copy holds the
    // icon without owning it until it is retained here.
    (void)(__bridge_retained void *)copy->_icon;
    return copy;
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    frame.origin.x += _indentation;
    frame.size.width = MAX(0.0, NSWidth(frame) - _indentation);
    if (_icon != nil) {
        NSRect iconRect = NSMakeRect(
            NSMinX(frame),
            NSMinY(frame) + floor((NSHeight(frame) - DUDeviceIconSize) / 2),
            DUDeviceIconSize, DUDeviceIconSize);
        [_icon drawInRect:iconRect
                 fromRect:NSZeroRect
                operation:NSCompositeSourceOver
                 fraction:1.0
           respectFlipped:YES
                    hints:nil];
    }
    CGFloat offset = DUDeviceIconSize + DUDeviceIconGap;
    frame.origin.x += offset;
    frame.size.width = MAX(0.0, NSWidth(frame) - offset);

    // A text cell draws at the top of its frame, the icon is centered.
    CGFloat textHeight = ceil([[self attributedStringValue] size].height);
    if (textHeight < NSHeight(frame)) {
        frame.origin.y += floor((NSHeight(frame) - textHeight) / 2);
        frame.size.height = textHeight;
    }
    [super drawInteriorWithFrame:frame inView:view];
}

@end
