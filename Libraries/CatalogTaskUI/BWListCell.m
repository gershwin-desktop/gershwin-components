/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWListCell.h"
#import "BWListEntry.h"

static const CGFloat kTextInset = 6.0;

@implementation BWListCell

- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)controlView
{
    id<BWListEntry> entry = [self objectValue];
    if (![(id)entry conformsToProtocol:@protocol(BWListEntry)]) {
        [super drawInteriorWithFrame:cellFrame inView:controlView];
        return;
    }

    /* The table swaps the text color to white for an active selection; the
       description is derived from it so it stays readable on either
       background. */
    NSColor *nameColor = [self textColor];
    NSColor *descColor = [nameColor colorWithAlphaComponent:0.6];

    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setLineBreakMode:NSLineBreakByTruncatingTail];

    NSDictionary *nameAttrs = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:[NSFont systemFontSize]],
        NSForegroundColorAttributeName: nameColor,
        NSParagraphStyleAttributeName: style
    };
    NSDictionary *descAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:[NSFont smallSystemFontSize]],
        NSForegroundColorAttributeName: descColor,
        NSParagraphStyleAttributeName: style
    };
    [style release];

    NSString *name = [entry name] ?: @"";
    NSString *desc = [entry desc] ?: @"";
    NSSize nameSize = [name sizeWithAttributes:nameAttrs];
    NSSize descSize = [desc sizeWithAttributes:descAttrs];
    CGFloat textWidth = NSWidth(cellFrame) - kTextInset * 2;
    CGFloat textHeight = nameSize.height + ([desc length] > 0 ? descSize.height : 0);
    CGFloat top = NSMinY(cellFrame) + floor((NSHeight(cellFrame) - textHeight) / 2);
    BOOL flipped = [controlView isFlipped];

    NSRect nameRect = NSMakeRect(NSMinX(cellFrame) + kTextInset,
                                 flipped ? top : NSMaxY(cellFrame) - (top - NSMinY(cellFrame)) - nameSize.height,
                                 textWidth, nameSize.height);
    [name drawInRect:nameRect withAttributes:nameAttrs];

    if ([desc length] > 0) {
        NSRect descRect = nameRect;
        descRect.size.height = descSize.height;
        descRect.origin.y = flipped ? NSMaxY(nameRect) : NSMinY(nameRect) - descSize.height;
        [desc drawInRect:descRect withAttributes:descAttrs];
    }
}

@end
