/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Where everything on the disks page goes, as plain geometry, so the
 * spacing rules of AppearanceMetrics.h can be checked without a
 * display.  All rects are in flipped coordinates (y grows downward), as
 * the page and its cards draw.
 */

#import <Foundation/Foundation.h>

/// The parts of one card (a disk or the home folder), relative to the card.
typedef struct {
    NSRect icon;
    NSRect name;
    NSRect bar; /* NSZeroRect when the card has no capacity bar */
    NSRect detail;
    NSRect button;
    CGFloat height;
} STDiskCardLayout;

/// Lays out a card "width" wide, given the heights of its two labels and
/// the size of its Scan button.
STDiskCardLayout STLayoutDiskCard(CGFloat width, CGFloat nameHeight, CGFloat detailHeight, NSSize button,
                                  BOOL hasBar);

/// The column the page's contents stand in: as wide as the page allows
/// up to its own width, kept the window's side margins away from the
/// edges and centered.
NSRect STDisksColumn(CGFloat pageWidth);

/// The space between the parts of the page.
CGFloat STDisksTitleGap(void);   /* between the title and the explanation */
CGFloat STDisksListGap(void);    /* between the explanation and the cards, and the cards and the button */
CGFloat STDisksCardGap(void);    /* between two cards */

/// The top of the contents: centered in the page when it is taller than
/// "contentHeight", else the window's top margin.
CGFloat STDisksContentTop(CGFloat pageHeight, CGFloat contentHeight);

/// How tall the page must be to show "contentHeight" starting at "top"
/// with the window's bottom margin below it, at least "visibleHeight".
CGFloat STDisksPageHeight(CGFloat top, CGFloat contentHeight, CGFloat visibleHeight);
