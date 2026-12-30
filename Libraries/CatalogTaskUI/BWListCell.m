/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWListCell.h"
#import "BWListEntry.h"

static const CGFloat kTextInset = 6.0;
static const CGFloat kIconSize = 32.0;

/* The drawing clips a line that is too long wherever the edge is and ignores
   a truncating line break mode, so the text is shortened before. */
static NSString *TextFittingWidth(NSString *text, NSDictionary *attributes, CGFloat width)
{
    if ([text sizeWithAttributes:attributes].width <= width) {
        return text;
    }
    NSUInteger fits = 0;
    NSUInteger tooLong = [text length];
    NSString *shortened = @"\u2026";
    while (fits + 1 < tooLong) {
        NSUInteger middle = (fits + tooLong) / 2;
        NSUInteger end = [text rangeOfComposedCharacterSequenceAtIndex:middle].location;
        NSString *candidate = [[text substringToIndex:end] stringByAppendingString:@"\u2026"];
        if ([candidate sizeWithAttributes:attributes].width <= width) {
            fits = middle;
            shortened = candidate;
        } else {
            tooLong = middle;
        }
    }
    return shortened;
}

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

    NSDictionary *nameAttrs = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:[NSFont systemFontSize]],
        NSForegroundColorAttributeName: nameColor
    };
    NSDictionary *descAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:[NSFont smallSystemFontSize]],
        NSForegroundColorAttributeName: descColor
    };

    CGFloat textLeft = NSMinX(cellFrame) + kTextInset;
    if ([(id)entry respondsToSelector:@selector(icon)]) {
        NSRect iconRect = NSMakeRect(textLeft,
                                     floor(NSMidY(cellFrame) - kIconSize / 2),
                                     kIconSize, kIconSize);
        [[entry icon] drawInRect:iconRect
                        fromRect:NSZeroRect
                       operation:NSCompositeSourceOver
                        fraction:1.0
                  respectFlipped:YES
                           hints:nil];
        textLeft = NSMaxX(iconRect) + kTextInset;
    }

    CGFloat textWidth = NSMaxX(cellFrame) - kTextInset - textLeft;
    NSString *name = TextFittingWidth([entry name] ?: @"", nameAttrs, textWidth);
    NSString *desc = TextFittingWidth([entry desc] ?: @"", descAttrs, textWidth);
    NSSize nameSize = [name sizeWithAttributes:nameAttrs];
    NSSize descSize = [desc sizeWithAttributes:descAttrs];
    CGFloat textHeight = nameSize.height + ([desc length] > 0 ? descSize.height : 0);
    CGFloat top = NSMinY(cellFrame) + floor((NSHeight(cellFrame) - textHeight) / 2);
    BOOL flipped = [controlView isFlipped];

    NSRect nameRect = NSMakeRect(textLeft,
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
