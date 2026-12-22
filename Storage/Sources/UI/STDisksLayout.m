/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STDisksLayout.h"
#import "STAppearance.h"

/* A card is a box around its contents, so, as with a group box, nothing
 * in it comes closer than 16 px to its edges. */
#define CARD_INSET METRICS_SPACE_16
/* The icon stands apart from the text as an alert's icon does from its
 * message (24 + 64 + 16 = 104). */
#define ICON_TEXT_GAP (METRICS_TEXT_LEFT - METRICS_ICON_LEFT - METRICS_ICON_SIDE)

STDiskCardLayout STLayoutDiskCard(CGFloat width, CGFloat nameHeight, CGFloat detailHeight, NSSize button,
                                  BOOL hasBar)
{
    STDiskCardLayout l;

    /* The text is two lines, or three with the bar; text elements stand
     * the title-to-message gap apart, and the bar is a control with the
     * detail line as its label, 8 px below it. */
    CGFloat block = nameHeight + METRICS_TITLE_MESSAGE_GAP + detailHeight;
    if (hasBar) {
        block += ST_CAPACITY_BAR_HEIGHT + METRICS_SPACE_8;
    }
    /* The tallest thing in the card sets its height. */
    CGFloat inner = MAX(METRICS_ICON_SIDE, MAX(block, button.height));
    l.height = inner + 2 * CARD_INSET;

    l.icon = NSMakeRect(CARD_INSET, floor((l.height - METRICS_ICON_SIDE) / 2), METRICS_ICON_SIDE,
                        METRICS_ICON_SIDE);
    l.button = NSMakeRect(width - CARD_INSET - button.width, floor((l.height - button.height) / 2), button.width,
                          button.height);

    CGFloat textLeft = NSMaxX(l.icon) + ICON_TEXT_GAP;
    /* The text and the button are separate groups of the card. */
    CGFloat textWidth = floor(MAX(0, NSMinX(l.button) - METRICS_SPACE_16 - textLeft));
    CGFloat y = floor((l.height - block) / 2);
    l.name = NSMakeRect(textLeft, y, textWidth, nameHeight);
    y = NSMaxY(l.name) + METRICS_TITLE_MESSAGE_GAP;
    if (hasBar) {
        /* on whole points, so the bar's outline is crisp */
        l.bar = NSMakeRect(textLeft, floor(y), textWidth, ST_CAPACITY_BAR_HEIGHT);
        y = NSMaxY(l.bar) + METRICS_SPACE_8;
    } else {
        l.bar = NSZeroRect;
    }
    l.detail = NSMakeRect(textLeft, y, textWidth, detailHeight);
    return l;
}

NSRect STDisksColumn(CGFloat pageWidth)
{
    CGFloat width = floor(MAX(0, MIN(ST_DISKS_WIDTH, pageWidth - 2 * METRICS_CONTENT_SIDE_MARGIN)));
    /* centered rather than hung on the left, as the layout rules ask */
    return NSMakeRect(floor((pageWidth - width) / 2), 0, width, 0);
}

CGFloat STDisksTitleGap(void)
{
    return METRICS_TITLE_MESSAGE_GAP;
}

CGFloat STDisksListGap(void)
{
    /* groups without a box around them stand 20 px apart */
    return METRICS_SPACE_20;
}

CGFloat STDisksCardGap(void)
{
    /* the cards are one list, so closer than separate groups, but each
     * card is boxed and keeps the subgroup space */
    return METRICS_SPACE_12;
}

CGFloat STDisksContentTop(CGFloat pageHeight, CGFloat contentHeight)
{
    /* The page has few things on it in a large window; centering them
     * keeps them from hanging under the title bar with the window's
     * whole lower half empty.  The margins still hold when it is full. */
    CGFloat room = pageHeight - METRICS_CONTENT_TOP_MARGIN - METRICS_CONTENT_BOTTOM_MARGIN - contentHeight;
    if (room <= 0) {
        return METRICS_CONTENT_TOP_MARGIN;
    }
    return floor(METRICS_CONTENT_TOP_MARGIN + room / 2);
}

CGFloat STDisksPageHeight(CGFloat top, CGFloat contentHeight, CGFloat visibleHeight)
{
    return MAX(top + contentHeight + METRICS_CONTENT_BOTTOM_MARGIN, visibleHeight);
}
