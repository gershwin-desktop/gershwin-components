/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The arithmetic of the results page's bars, kept apart from AppKit so
 * the spacing rules of the desktop's appearance metrics are tested
 * without a display.  Every measure comes in as an argument: the window
 * passes the metrics, the tests pass the same numbers.
 */

#ifndef STLayout_h
#define STLayout_h

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The width of a push button whose title is "titleWidth" wide: the
 * title keeps "titleMargin" on each side inside the pill, the button is
 * never narrower than "minWidth", and the width is rounded up to the
 * 2 px grid every measure of the layout keeps, so a row of buttons
 * stays on it. */
double st_button_width(double titleWidth, double titleMargin, double minWidth);

/* Lays out a row of "count" items of the given widths that ends at
 * "right", the first item rightmost.  Neighbors stand "gap" apart, or
 * "groupGap" apart where newGroup[i] is set (item i starts a group of
 * its own, to the left of the one before it); newGroup may be NULL.
 * Writes each item's left edge to "x" and returns the left edge of the
 * whole row. */
double st_row_from_right(double right, const double *widths, const int *newGroup, size_t count, double gap,
                         double groupGap, double *x);

/* Where an item "height" high stands so that its middle is the middle
 * of a row from "y" that is "rowHeight" high, on a whole point, so text
 * and outlines stay crisp. */
double st_center_in_row(double y, double rowHeight, double height);

#ifdef __cplusplus
}
#endif

#endif /* STLayout_h */
