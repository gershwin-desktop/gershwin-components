/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLImageTextCell.h"

static const CGFloat kImageSide = 16.0;
static const CGFloat kGap = 4.0;

@implementation SLImageTextCell

- (id)copyWithZone:(NSZone *)zone
{
    SLImageTextCell *copy = [super copyWithZone:zone];
    // NSCell copies bytes: the copy holds the pointer without owning it.
    // Clearing it through ARC would release the original's image, so the
    // slot is cleared without a release and the reference taken anew.
    memset((void *)&copy->_image, 0, sizeof(id));
    copy.image = _image;
    return copy;
}

- (NSRect)textFrameFor:(NSRect)frame
{
    if (_image == nil) {
        return frame;
    }
    frame.origin.x += kImageSide + kGap;
    frame.size.width -= kImageSide + kGap;
    return frame;
}

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
    if (_image) {
        NSRect r = NSMakeRect(NSMinX(frame) + 1, NSMidY(frame) - kImageSide / 2, kImageSide, kImageSide);
        [_image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1
            respectFlipped:YES hints:nil];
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
