/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "STLayout.h"

#include <math.h>

/* The grid every space and size of the layout is a multiple of. */
static const double kGrid = 2.0;

double st_button_width(double titleWidth, double titleMargin, double minWidth)
{
    double width = titleWidth + 2 * titleMargin;
    if (width < minWidth) {
        width = minWidth;
    }
    return ceil(width / kGrid) * kGrid;
}

double st_row_from_right(double right, const double *widths, const int *newGroup, size_t count, double gap,
                         double groupGap, double *x)
{
    double edge = right;
    size_t i;
    for (i = 0; i < count; i++) {
        if (i > 0) {
            edge -= newGroup != NULL && newGroup[i] ? groupGap : gap;
        }
        edge -= widths[i];
        x[i] = edge;
    }
    return edge;
}

double st_center_in_row(double y, double rowHeight, double height)
{
    return floor(y + (rowHeight - height) / 2);
}
