/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The treemap: rectangles whose areas match the sizes, laid out with the
 * squarified method of Bruls, Huizing and van Wijk ("Squarified
 * Treemaps", 2000), so that the tiles stay close to squares and are easy
 * to point at; and the soft "cushion" shading of van Wijk and van de
 * Wetering ("Cushion Treemaps", 1999), so that nested tiles can be told
 * apart without drawing lines between them.
 */

#ifndef STTreemap_h
#define STTreemap_h

#include <stddef.h>
#include <stdint.h>

#include "STScan.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct st_rect {
    double x, y, w, h;
} st_rect;

/* Lays out "count" sizes, largest first (as given; the caller sorts),
 * inside "bounds", writing one rectangle per size into "out".  Zero sizes
 * get empty rectangles.  The rectangles cover the bounds exactly when the
 * total is positive. */
void st_squarify(const double *sizes, size_t count, st_rect bounds, st_rect *out);

/* A drawn tile of a scan's treemap. */
typedef struct st_tile {
    st_rect rect;
    uint32_t node;     /* the file or folder it shows */
    uint32_t top;      /* the child of the shown folder it lies in */
    uint16_t depth;    /* 0 for the children of the shown folder */
    uint8_t kind;      /* st_kind, for the color */
    uint8_t leaf;      /* drawn as a cushion (not divided further) */
    uint32_t count;    /* when not 0: this many small items of the folder
                          "node", too small for tiles of their own, shown
                          together */
    uint64_t bytes;    /* the space those small items take */
    double surface[4]; /* cushion coefficients: x^2, x, y^2, y */
} st_tile;

typedef struct st_tiles {
    st_tile *tiles;
    size_t count;
    size_t capacity;
} st_tiles;

/* Lays out the folder "index" of a scan into "bounds".  Folders are
 * divided down to tiles of about "min_area" square units; smaller things
 * are left inside the tile of their folder.  The caller holds the scan
 * lock while it runs.  Returns 0, or -1 when memory runs out. */
int st_treemap_build(st_scan *scan, uint32_t index, st_rect bounds, double min_area,
                     st_tiles *tiles);

void st_tiles_free(st_tiles *tiles);

/* The whole pixels a rectangle is drawn on: columns x0 to x1 - 1, rows
 * y0 to y1 - 1.  Each edge goes to the nearest pixel boundary, so tiles
 * that meet share no pixel and leave none out, and a tile narrower than
 * a pixel may get none. */
void st_rect_pixels(st_rect r, int *x0, int *y0, int *x1, int *y1);

/* The tile drawn under a point: the leaf whose pixels hold the pixel the
 * point lies in, so that a click finds exactly the tile seen there, also
 * on the edges between tiles.  -1 outside the picture. */
long st_tiles_hit(const st_tiles *tiles, double x, double y);

/* The tile that shows "node" itself, or with "small" set, the tile of the
 * small items of the folder "node"; -1 when it has none (it is too small
 * and drawn as part of another tile). */
long st_tiles_find(const st_tiles *tiles, uint32_t node, int small);

/* Shades the leaf tiles into a 32-bit RGBA pixel buffer of width x height
 * (row 0 at the top, "stride" bytes per row).  colors holds one RGB triple
 * (0..1) per kind. */
void st_treemap_render(const st_tiles *tiles, uint8_t *pixels, int width, int height,
                       size_t stride, const double colors[][3]);

#ifdef __cplusplus
}
#endif

#endif /* STTreemap_h */
