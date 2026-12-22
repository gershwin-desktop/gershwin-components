/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STCells.h"
#import "STAppearance.h"
#import "STScanModel.h"
#import "STFormat.h"
#include "STBar.h"

void STDrawCapacityBar(NSRect frame, double fraction, NSColor *color)
{
    CGFloat radius = NSHeight(frame) / 2;
    NSBezierPath *track = [NSBezierPath bezierPathWithRoundedRect:frame xRadius:radius yRadius:radius];
    [STBarTrackColor() set];
    [track fill];
    if (fraction > 0) {
        NSRect used = frame;
        used.size.width = MAX(NSHeight(frame), NSWidth(frame) * MIN(fraction, 1.0));
        NSBezierPath *bar = [NSBezierPath bezierPathWithRoundedRect:used xRadius:radius yRadius:radius];
        [color set];
        [bar fill];
        /* a soft light along the top, as on the classic progress bars */
        NSRect shine = used;
        shine.size.height = NSHeight(used) / 2;
        shine.origin.y = NSMaxY(used) - shine.size.height;
        [[NSColor colorWithCalibratedWhite:1.0 alpha:0.25] set];
        [[NSBezierPath bezierPathWithRoundedRect:shine xRadius:radius / 2 yRadius:radius / 2] fill];
    }
    [STBarEdgeColor() set];
    [track setLineWidth:1];
    [track stroke];
}

void STDrawSegmentBar(NSRect frame, const uint64_t *segments, NSArray *colors, size_t count)
{
    CGFloat radius = NSHeight(frame) / 2;
    NSBezierPath *track = [NSBezierPath bezierPathWithRoundedRect:frame xRadius:radius yRadius:radius];
    [STFreeColor() set];
    [track fill];
    int width = (int)lround(NSWidth(frame));
    int *pixels = count > 0 ? calloc(count, sizeof *pixels) : NULL;
    if (pixels != NULL && width > 0) {
        /* whole pixels that add up to the bar, so no seam shows */
        st_bar_pixels(segments, count, width, pixels);
        [NSGraphicsContext saveGraphicsState];
        [track addClip];
        CGFloat x = NSMinX(frame);
        size_t i;
        for (i = 0; i < count; i++) {
            if (pixels[i] > 0 && i < [colors count]) {
                [(NSColor *)colors[i] set];
                NSRectFill(NSMakeRect(x, NSMinY(frame), pixels[i], NSHeight(frame)));
            }
            x += pixels[i];
        }
        /* a soft light along the top of the used part, as on the classic
         * progress bars; free space stays flat */
        CGFloat usedWidth = x - NSMinX(frame) - (count > 0 ? pixels[count - 1] : 0);
        if (usedWidth > 0) {
            BOOL flipped = [[NSView focusView] isFlipped];
            NSRect shine = NSMakeRect(NSMinX(frame), flipped ? NSMinY(frame) : NSMidY(frame), usedWidth,
                                      NSHeight(frame) / 2);
            [[NSColor colorWithCalibratedWhite:1.0 alpha:0.25] set];
            NSRectFillUsingOperation(shine, NSCompositeSourceOver);
        }
        [NSGraphicsContext restoreGraphicsState];
    }
    free(pixels);
    [STBarEdgeColor() set];
    [track setLineWidth:1];
    [track stroke];
}

@implementation STNameCell

- (instancetype)init
{
    if ((self = [super init])) {
        _leadingInset = METRICS_SPACE_8 / 2;
    }
    return self;
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    STItem *item = [self objectValue];
    if (![item isKindOfClass:[STItem class]]) {
        return;
    }
    NSImage *icon = item.isTrash ? STTrashIcon() : STIconForItem(item.name, item.isFolder);
    NSRect iconRect = NSMakeRect(NSMinX(frame) + _leadingInset,
                                 NSMidY(frame) - ST_LIST_ICON_SIDE / 2, ST_LIST_ICON_SIDE, ST_LIST_ICON_SIDE);
    [icon drawInRect:iconRect fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0
      respectFlipped:YES hints:nil];

    NSColor *color = [self isHighlighted] ? [NSColor selectedControlTextColor] : [NSColor controlTextColor];
    NSString *text = item.name;
    if (item.isUnreadable) {
        text = [NSString stringWithFormat:NSLocalizedString(@"%@ (could not be read)", @"list name"), text];
        color = [self isHighlighted] ? color : STQuietTextColor();
    }
    NSDictionary *attrs = @{
        NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_13,
        NSForegroundColorAttributeName : color
    };
    CGFloat left = NSMaxX(iconRect) + METRICS_SPACE_8 / 2;
    CGFloat room = NSMaxX(frame) - left;
    /* Files from many folders say which folder, smaller and quieter, so
     * that files of the same name can be told apart.  The name comes
     * first and keeps most of the room. */
    NSDictionary *folderAttrs = @{
        NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_11,
        NSForegroundColorAttributeName : [self isHighlighted] ? color : STQuietTextColor()
    };
    NSString *folder = item.folder;
    CGFloat nameRoom = room;
    if (folder != nil) {
        CGFloat need = [text sizeWithAttributes:attrs].width;
        nameRoom = MIN(need, MAX(room * 0.6, room - [folder sizeWithAttributes:folderAttrs].width - METRICS_SPACE_8));
    }
    /* shortened in the middle, so both the start of a long name and its
     * extension stay readable */
    text = STTruncateMiddle(text, nameRoom, ^CGFloat(NSString *t) {
        return [t sizeWithAttributes:attrs].width;
    });
    NSSize size = [text sizeWithAttributes:attrs];
    NSRect textRect = NSMakeRect(left, NSMidY(frame) - size.height / 2, nameRoom, size.height);
    [text drawInRect:textRect withAttributes:attrs];
    CGFloat folderLeft = left + size.width + METRICS_SPACE_8;
    if (folder != nil && NSMaxX(frame) - folderLeft >= METRICS_SPACE_24) {
        folder = STTruncateMiddle(folder, NSMaxX(frame) - folderLeft, ^CGFloat(NSString *t) {
            return [t sizeWithAttributes:folderAttrs].width;
        });
        NSSize fs = [folder sizeWithAttributes:folderAttrs];
        /* on the name's baseline, not centered on its own */
        NSFont *big = METRICS_FONT_SYSTEM_REGULAR_13, *small = METRICS_FONT_SYSTEM_REGULAR_11;
        CGFloat y = NSMinY(textRect) + [big descender] * -1 - [small descender] * -1;
        if ([view isFlipped]) {
            y = NSMaxY(textRect) - fs.height + ([big descender] - [small descender]);
        }
        [folder drawInRect:NSMakeRect(folderLeft, y, NSMaxX(frame) - folderLeft, fs.height)
            withAttributes:folderAttrs];
    }
}

@end

@implementation STShareCell

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    NSArray *value = [self objectValue];
    if (![value isKindOfClass:[NSArray class]] || [value count] < 2) {
        return;
    }
    double fraction = [value[0] doubleValue];
    int kind = [value[1] intValue];
    NSRect bar = NSInsetRect(frame, METRICS_SPACE_8 / 2, 0);
    bar.origin.y = NSMidY(frame) - ST_SHARE_BAR_HEIGHT / 2;
    bar.size.height = ST_SHARE_BAR_HEIGHT;
    /* folders hold all kinds, so they get a color of their own */
    STDrawCapacityBar(bar, fraction, kind < 0 ? STFolderColor() : STKindColor((st_kind)kind));
}

@end

@implementation STCapacityView {
    uint64_t _segments[2]; /* used, free */
}

- (void)setTotal:(uint64_t)total available:(uint64_t)available
{
    st_bar_segments(NULL, 0, total, available, _segments);
    [self setToolTip:[NSString stringWithFormat:NSLocalizedString(@"Used: %@\nFree: %@", @"capacity bar tooltip"),
                                                STFormatSize(_segments[0]), STFormatSize(_segments[1])]];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect
{
    STDrawSegmentBar(NSInsetRect([self bounds], 0.5, 0.5), _segments, @[ STFolderColor(), STFreeColor() ], 2);
}

@end

@implementation STListView

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    BOOL plain = ([event modifierFlags] & (NSCommandKeyMask | NSAlternateKeyMask | NSControlKeyMask)) == 0;
    if (plain && _returnAction != NULL && [self selectedRow] >= 0
        && (c == NSCarriageReturnCharacter || c == NSEnterCharacter || c == NSNewlineCharacter)) {
        [NSApp sendAction:_returnAction to:[self target] from:self];
        return;
    }
    [super keyDown:event];
}

@end

@implementation STSplitView

- (CGFloat)dividerThickness
{
    return ST_DIVIDER_THICKNESS;
}

- (void)drawDividerInRect:(NSRect)rect
{
    [STDividerColor() set];
    NSRectFill(rect);
}

@end
