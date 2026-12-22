/* t_DisksLayout.m - the disks page keeps the spacing rules of
 * AppearanceMetrics.h: nothing in a card within 16 px of its edges, the
 * icon as far from the text as in an alert, 8 px between text lines and
 * between the bar and its label, spacing on the 2 px grid, the column
 * centered within the side margins, and the contents centered in a tall
 * page without leaving the top and bottom margins.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "STDisksLayout.h"
#import "STAppearance.h"

static NSString * const kToolDescription = @"Disks page layout";

static BOOL onGrid(CGFloat v)
{
    return fmod(v, 2.0) == 0.0;
}

static BOOL inside(NSRect r, NSRect card, CGFloat inset)
{
    return NSMinX(r) >= NSMinX(card) + inset && NSMaxX(r) <= NSMaxX(card) - inset
        && NSMinY(r) >= NSMinY(card) + inset && NSMaxY(r) <= NSMaxY(card) - inset;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    const CGFloat width = 650, nameH = 16, detailH = 14;
    const NSSize button = NSMakeSize(METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT);

    STDiskCardLayout d = STLayoutDiskCard(width, nameH, detailH, button, YES);
    NSRect card = NSMakeRect(0, 0, width, d.height);
    PASS(inside(d.icon, card, METRICS_SPACE_16) && inside(d.name, card, METRICS_SPACE_16)
             && inside(d.bar, card, METRICS_SPACE_16) && inside(d.detail, card, METRICS_SPACE_16)
             && inside(d.button, card, METRICS_SPACE_16),
         "nothing in a card comes within 16 px of its edges");
    PASS(NSMinX(d.icon) == METRICS_SPACE_16 && NSMaxX(d.button) == width - METRICS_SPACE_16,
         "the icon and the button keep exactly that inset at the sides");
    PASS(d.height == METRICS_ICON_SIDE + 2 * METRICS_SPACE_16, "the icon, the tallest part, sets the height");
    PASS(onGrid(d.height), "the card's height is on the 2 px grid");
    PASS(NSWidth(d.icon) == METRICS_ICON_SIDE && NSHeight(d.icon) == METRICS_ICON_SIDE,
         "the icon is dialog sized");
    PASS(NSMinX(d.name) - NSMaxX(d.icon) == METRICS_TEXT_LEFT - METRICS_ICON_LEFT - METRICS_ICON_SIDE,
         "the text stands as far from the icon as an alert's message does");
    PASS(NSMinX(d.name) == NSMinX(d.bar) && NSMinX(d.bar) == NSMinX(d.detail),
         "name, bar and detail share one left edge");
    PASS(NSMinY(d.bar) - NSMaxY(d.name) == METRICS_TITLE_MESSAGE_GAP, "8 px from the name to the bar");
    PASS(NSMinY(d.detail) - NSMaxY(d.bar) == METRICS_SPACE_8, "8 px from the bar to its label");
    PASS(NSHeight(d.bar) == ST_CAPACITY_BAR_HEIGHT && NSMinY(d.bar) == floor(NSMinY(d.bar))
             && NSWidth(d.bar) == floor(NSWidth(d.bar)),
         "the bar stands on whole points");
    PASS(NSMinX(d.button) - NSMaxX(d.bar) == METRICS_SPACE_16, "the text and the button are 16 px apart");
    PASS(fabs(NSMidY(d.button) - d.height / 2) <= 0.5 && fabs(NSMidY(d.icon) - d.height / 2) <= 0.5,
         "icon and button are centered in the card");
    CGFloat textTop = NSMinY(d.name) - NSMinY(card), textBottom = NSMaxY(card) - NSMaxY(d.detail);
    PASS(fabs(textTop - textBottom) <= 1, "the text is centered in the card");

    STDiskCardLayout h = STLayoutDiskCard(width, nameH, detailH, button, NO);
    PASS(NSIsEmptyRect(h.bar), "a card without a size has no bar");
    PASS(NSMinY(h.detail) - NSMaxY(h.name) == METRICS_TITLE_MESSAGE_GAP, "its two lines stand 8 px apart");
    PASS(h.height == d.height, "cards with and without a bar are equally tall");

    /* text taller than the icon, as in a large font, grows the card */
    STDiskCardLayout t = STLayoutDiskCard(width, 40, 30, button, YES);
    PASS(NSMinY(t.name) >= METRICS_SPACE_16 && t.height - NSMaxY(t.detail) >= METRICS_SPACE_16,
         "tall text grows the card and keeps the inset");

    /* a card narrower than its parts never gets a negative text width */
    STDiskCardLayout n = STLayoutDiskCard(150, nameH, detailH, button, YES);
    PASS(NSWidth(n.bar) >= 0 && NSWidth(n.name) >= 0, "a narrow card keeps its text widths at zero or more");

    NSRect wide = STDisksColumn(1000);
    PASS(NSWidth(wide) == ST_DISKS_WIDTH, "a wide page uses the column's own width");
    PASS(fabs(NSMinX(wide) - (1000 - NSMaxX(wide))) <= 1, "and centers it");
    NSRect narrow = STDisksColumn(500);
    PASS(NSMinX(narrow) == METRICS_CONTENT_SIDE_MARGIN && NSMaxX(narrow) == 500 - METRICS_CONTENT_SIDE_MARGIN,
         "a narrow page keeps the window's side margins");

    PASS(STDisksTitleGap() == METRICS_TITLE_MESSAGE_GAP, "title and explanation stand 8 px apart");
    PASS(STDisksListGap() == METRICS_SPACE_20, "groups without a box stand 20 px apart");
    PASS(onGrid(STDisksCardGap()) && STDisksCardGap() < STDisksListGap(),
         "cards of one list stand closer than separate groups, on the grid");

    CGFloat top = STDisksContentTop(660, 300);
    PASS(top > METRICS_CONTENT_TOP_MARGIN, "a tall page moves the contents down");
    PASS(fabs((top - METRICS_CONTENT_TOP_MARGIN) - (660 - METRICS_CONTENT_BOTTOM_MARGIN - top - 300)) <= 1,
         "to the middle between the margins");
    PASS(STDisksContentTop(300, 600) == METRICS_CONTENT_TOP_MARGIN, "a full page starts at the top margin");
    PASS(STDisksPageHeight(METRICS_CONTENT_TOP_MARGIN, 600, 300)
             == METRICS_CONTENT_TOP_MARGIN + 600 + METRICS_CONTENT_BOTTOM_MARGIN,
         "and scrolls far enough to keep the bottom margin");
    PASS(STDisksPageHeight(top, 300, 660) == 660, "a page that fits is as tall as the window");

    [arp release];
    return 0;
}
