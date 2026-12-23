/* t_Layout.m - the spacing of the results page's bars: button widths on
 * the 2 px grid with room around their titles, a row of buttons from
 * the right edge with a wider gap between groups, and items centered on
 * a row.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "STLayout.h"

static NSString * const kToolDescription = @"Results page bar layout";

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    /* the theme's measures: 16 px around a title, 100 px at least,
     * 12 px between buttons, 24 px between groups */
    PASS(st_button_width(20, 16, 100) == 100, "a short title gets the standard minimum width");
    PASS(st_button_width(100, 16, 100) == 132, "a long title keeps its margin on each side");
    PASS(st_button_width(100.5, 16, 100) == 134, "widths are rounded up to the 2 px grid");
    PASS(st_button_width(101, 16, 100) == 134, "an odd width goes up, never cutting into the margin");

    double widths[3] = { 132, 100, 100 };
    int groups[3] = { 0, 0, 1 };
    double x[3];
    double left = st_row_from_right(976, widths, groups, 3, 12, 24, x);
    PASS(x[0] == 844, "the first button ends at the right margin");
    PASS(x[1] == 844 - 12 - 100, "the next stands the button spacing to its left");
    PASS(x[2] == x[1] - 24 - 100, "a new group stands the wider gap apart");
    PASS(left == x[2], "the row ends at its leftmost button");

    double y[2];
    left = st_row_from_right(100, widths, NULL, 2, 12, 24, y);
    PASS(y[0] == -32 && y[1] == -144, "without groups every gap is the button spacing");
    PASS(st_row_from_right(50, widths, NULL, 0, 12, 24, y) == 50, "an empty row takes no room");

    PASS(st_center_in_row(20, 20, 16) == 22, "a spinner sits in the middle of a button row");
    PASS(st_center_in_row(20, 20, 13) == 23, "odd heights land on a whole point");

    [arp release];
    return 0;
}
