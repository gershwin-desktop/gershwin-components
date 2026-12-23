/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "STTreemap.h"
#include "STKind.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

/* ---- squarified layout ------------------------------------------------ */

/* The worst aspect ratio of a row of areas of total "sum" whose smallest
 * and largest are rmin and rmax, laid along a side of length "side". */
static double worst_ratio(double sum, double rmin, double rmax, double side)
{
    double s2 = sum * sum;
    double w2 = side * side;
    double a = w2 * rmax / s2;
    double b = s2 / (w2 * rmin);
    return a > b ? a : b;
}

void st_squarify(const double *sizes, size_t count, st_rect bounds, st_rect *out)
{
    double total = 0;
    size_t i;
    for (i = 0; i < count; i++) {
        out[i] = (st_rect){ bounds.x, bounds.y, 0, 0 };
        if (sizes[i] > 0) {
            total += sizes[i];
        }
    }
    if (total <= 0 || bounds.w <= 0 || bounds.h <= 0) {
        return;
    }
    double scale = bounds.w * bounds.h / total;
    st_rect r = bounds;
    double left = total; /* size not yet placed */

    i = 0;
    while (i < count) {
        if (sizes[i] <= 0) {
            out[i] = (st_rect){ r.x, r.y, 0, 0 };
            i++;
            continue;
        }
        int wide = r.w >= r.h;
        double side = wide ? r.h : r.w;

        /* Grow the row while that makes its worst tile squarer. */
        size_t end = i;
        double sum = 0, rmin = 0, rmax = 0, best = INFINITY;
        while (end < count) {
            double a = sizes[end] > 0 ? sizes[end] * scale : 0;
            if (a <= 0) {
                end++;
                continue;
            }
            double nsum = sum + a;
            double nmin = (rmin == 0 || a < rmin) ? a : rmin;
            double nmax = a > rmax ? a : rmax;
            double ratio = worst_ratio(nsum, nmin, nmax, side);
            if (ratio > best) {
                break;
            }
            best = ratio;
            sum = nsum;
            rmin = nmin;
            rmax = nmax;
            end++;
        }
        double rowSize = sum / scale;
        int last = rowSize >= left * (1 - 1e-12);
        /* The last row takes all that is left, so the tiles meet the edge. */
        double thick = last ? (wide ? r.w : r.h) : sum / side;
        double pos = wide ? r.y : r.x;
        double limit = wide ? r.y + r.h : r.x + r.w;
        size_t k, lastPositive = i;
        for (k = i; k < end; k++) {
            if (sizes[k] > 0) {
                lastPositive = k;
            }
        }
        for (k = i; k < end; k++) {
            if (sizes[k] <= 0) {
                out[k] = (st_rect){ r.x, r.y, 0, 0 };
                continue;
            }
            double len = sizes[k] * scale / thick;
            if (k == lastPositive) {
                len = limit - pos; /* no gap from rounding */
            }
            out[k] = wide ? (st_rect){ r.x, pos, thick, len } : (st_rect){ pos, r.y, len, thick };
            pos += len;
        }
        if (wide) {
            r.x += thick;
            r.w -= thick;
        } else {
            r.y += thick;
            r.h -= thick;
        }
        if (r.w < 0) {
            r.w = 0;
        }
        if (r.h < 0) {
            r.h = 0;
        }
        left -= rowSize;
        i = end;
        if (last) {
            for (; i < count; i++) {
                out[i] = (st_rect){ r.x, r.y, 0, 0 };
            }
        }
    }
}

/* ---- the tiles of a folder -------------------------------------------- */

/* Cushion heights: each level a little flatter than the one above. */
#define ST_CUSHION_HEIGHT 0.5
#define ST_CUSHION_FALLOFF 0.75

static void add_ridge(double x1, double x2, double h, double *s1, double *s2)
{
    if (x2 - x1 <= 0) {
        return;
    }
    *s1 += 4 * h * (x2 + x1) / (x2 - x1);
    *s2 -= 4 * h / (x2 - x1);
}

static int tiles_push(st_tiles *t, const st_tile *tile)
{
    if (t->count == t->capacity) {
        size_t cap = t->capacity ? t->capacity * 2 : 1024;
        st_tile *grown = realloc(t->tiles, cap * sizeof *grown);
        if (grown == NULL) {
            return -1;
        }
        t->tiles = grown;
        t->capacity = cap;
    }
    t->tiles[t->count++] = *tile;
    return 0;
}

static int has_size(st_scan *scan, const st_node *folder)
{
    uint32_t c;
    for (c = folder->first_child; c != ST_NONE; c = st_scan_node(scan, c)->next_sibling) {
        if (st_scan_node(scan, c)->alloc > 0) {
            return 1;
        }
    }
    return 0;
}

static st_kind kind_of(const st_node *n)
{
    return st_kind_for_name(n->name, n->name_len, n->type == ST_TYPE_DIR, (n->flags & ST_FLAG_EXEC) != 0);
}

/* The kind that takes the most space among files, so that a tile of small
 * pictures looks like pictures, not like a gray folder.  Folders inside
 * are not opened: their own tiles say what they hold when they are big
 * enough to have tiles. */
static void add_kind(uint64_t *bytes, const st_node *n)
{
    if (n->type != ST_TYPE_DIR) {
        bytes[kind_of(n)] += n->alloc ? n->alloc : 1;
    }
}

static st_kind most_bytes(const uint64_t *bytes)
{
    st_kind best = ST_KIND_OTHER;
    int k;
    for (k = 0; k < ST_KIND_COUNT; k++) {
        if (bytes[k] > bytes[best]) {
            best = (st_kind)k;
        }
    }
    return best;
}

static st_kind folder_kind(st_scan *scan, const st_node *folder)
{
    uint64_t bytes[ST_KIND_COUNT] = { 0 };
    uint32_t c;
    for (c = folder->first_child; c != ST_NONE; c = st_scan_node(scan, c)->next_sibling) {
        add_kind(bytes, st_scan_node(scan, c));
    }
    return most_bytes(bytes);
}

typedef struct {
    uint32_t node;
    uint32_t top;
    st_rect rect;
    uint16_t depth;
    uint8_t in_app;
    double surface[4];
} st_work;

int st_treemap_build(st_scan *scan, uint32_t index, st_rect bounds, double min_area, st_tiles *tiles)
{
    tiles->count = 0;
    if (min_area < 1) {
        min_area = 1;
    }
    size_t cap = 256, top = 0;
    st_work *stack = malloc(cap * sizeof *stack);
    uint32_t kidsCap = 1024;
    uint32_t *kids = malloc(kidsCap * sizeof *kids);
    double *sizes = malloc(kidsCap * sizeof *sizes);
    st_rect *rects = malloc(kidsCap * sizeof *rects);
    if (stack == NULL || kids == NULL || sizes == NULL || rects == NULL) {
        free(stack);
        free(kids);
        free(sizes);
        free(rects);
        return -1;
    }
    int failed = 0;

    /* The shown folder itself is not a tile; its children are the top. */
    st_work first = { index, ST_NONE, bounds, 0, 0, { 0, 0, 0, 0 } };
    st_node *shown = st_scan_node(scan, index);
    first.in_app = shown && st_kind_for_name(shown->name, shown->name_len, 1, 0) == ST_KIND_APPS;
    int root = 1;
    stack[top++] = first;

    while (top > 0 && !failed) {
        st_work w = stack[--top];
        st_node *n = st_scan_node(scan, w.node);
        if (!root) {
            double h = ST_CUSHION_HEIGHT * pow(ST_CUSHION_FALLOFF, w.depth);
            add_ridge(w.rect.x, w.rect.x + w.rect.w, h, &w.surface[1], &w.surface[0]);
            add_ridge(w.rect.y, w.rect.y + w.rect.h, h, &w.surface[3], &w.surface[2]);
        }
        /* A folder whose contents take no space has nothing to divide, and
         * the Trash is one item. */
        int divide = n->type == ST_TYPE_DIR && n->first_child != ST_NONE
            && (root || !(n->flags & ST_FLAG_TRASH)) && has_size(scan, n)
            && (root || (w.rect.w * w.rect.h >= min_area * 4 && w.rect.w >= 3 && w.rect.h >= 3));
        int in_app = w.in_app;
        if (!root) {
            st_kind kind = kind_of(n);
            if (kind == ST_KIND_APPS && n->type == ST_TYPE_DIR) {
                in_app = 1;
            } else if (!divide && n->type == ST_TYPE_DIR && !(n->flags & ST_FLAG_TRASH)) {
                kind = folder_kind(scan, n);
            }
            st_tile tile;
            memset(&tile, 0, sizeof tile);
            tile.rect = w.rect;
            tile.node = w.node;
            tile.top = w.top;
            tile.depth = w.depth;
            tile.kind = (uint8_t)(in_app ? ST_KIND_APPS : kind);
            tile.leaf = !divide;
            memcpy(tile.surface, w.surface, sizeof tile.surface);
            if (tiles_push(tiles, &tile) != 0) {
                failed = 1;
                break;
            }
        }
        if (!divide) {
            root = 0;
            continue;
        }
        uint32_t count = st_scan_children(scan, w.node, kids, kidsCap);
        if (count > kidsCap) {
            uint32_t ncap = count;
            uint32_t *k2 = realloc(kids, ncap * sizeof *k2);
            if (k2) {
                kids = k2;
            }
            double *s2 = realloc(sizes, ncap * sizeof *s2);
            if (s2) {
                sizes = s2;
            }
            st_rect *r2 = realloc(rects, ncap * sizeof *r2);
            if (r2) {
                rects = r2;
            }
            if (!k2 || !s2 || !r2) {
                failed = 1;
                break;
            }
            kidsCap = ncap;
            count = st_scan_children(scan, w.node, kids, kidsCap);
        }
        uint32_t i;
        double sum = 0;
        for (i = 0; i < count; i++) {
            sizes[i] = (double)st_scan_node(scan, kids[i])->alloc;
            sum += sizes[i];
        }
        /* The items too small for a tile one could point at are drawn
         * together as one, so that a folder of thousands of small files
         * still shows, and says what it holds, instead of a blank.  They
         * come last, as the children are sorted largest first. */
        uint32_t laid = count, small = 0;
        double scale = sum > 0 ? w.rect.w * w.rect.h / sum : 0;
        for (i = 0; i < count; i++) {
            if (sizes[i] * scale < min_area) {
                break;
            }
        }
        if (count - i >= 2) {
            small = i;
            laid = i + 1;
            double rest = 0;
            uint32_t j;
            for (j = i; j < count; j++) {
                rest += sizes[j];
            }
            sizes[i] = rest;
        }
        st_squarify(sizes, laid, w.rect, rects);
        if (laid < count) {
            st_rect r = rects[laid - 1];
            st_tile tile;
            memset(&tile, 0, sizeof tile);
            tile.rect = r;
            tile.node = w.node;
            tile.top = root ? ST_NONE : w.top;
            tile.depth = (uint16_t)(root ? 0 : w.depth + 1);
            uint64_t bytes[ST_KIND_COUNT] = { 0 };
            uint32_t j;
            for (j = small; j < count; j++) {
                add_kind(bytes, st_scan_node(scan, kids[j]));
            }
            tile.kind = (uint8_t)(in_app ? ST_KIND_APPS : most_bytes(bytes));
            tile.leaf = 1;
            tile.count = count - small;
            tile.bytes = (uint64_t)sizes[laid - 1];
            double h = ST_CUSHION_HEIGHT * pow(ST_CUSHION_FALLOFF, tile.depth);
            memcpy(tile.surface, w.surface, sizeof tile.surface);
            add_ridge(r.x, r.x + r.w, h, &tile.surface[1], &tile.surface[0]);
            add_ridge(r.y, r.y + r.h, h, &tile.surface[3], &tile.surface[2]);
            if (r.w > 0 && r.h > 0 && tiles_push(tiles, &tile) != 0) {
                failed = 1;
                break;
            }
        }
        for (i = laid < count ? laid - 1 : count; i > 0; i--) {
            st_rect r = rects[i - 1];
            if (r.w <= 0 || r.h <= 0) {
                continue;
            }
            if (top == cap) {
                st_work *grown = realloc(stack, cap * 2 * sizeof *grown);
                if (grown == NULL) {
                    failed = 1;
                    break;
                }
                stack = grown;
                cap *= 2;
            }
            st_work child = { kids[i - 1], root ? kids[i - 1] : w.top, r,
                              (uint16_t)(root ? 0 : w.depth + 1), (uint8_t)in_app,
                              { w.surface[0], w.surface[1], w.surface[2], w.surface[3] } };
            stack[top++] = child;
        }
        root = 0;
    }
    free(stack);
    free(kids);
    free(sizes);
    free(rects);
    return failed ? -1 : 0;
}

void st_tiles_free(st_tiles *tiles)
{
    free(tiles->tiles);
    tiles->tiles = NULL;
    tiles->count = tiles->capacity = 0;
}

void st_rect_pixels(st_rect r, int *x0, int *y0, int *x1, int *y1)
{
    *x0 = (int)floor(r.x + 0.5);
    *x1 = (int)floor(r.x + r.w + 0.5);
    *y0 = (int)floor(r.y + 0.5);
    *y1 = (int)floor(r.y + r.h + 0.5);
}

/* Hit testing works on the pixels the renderer paints, not on the exact
 * rectangles: those differ by up to half a pixel at every edge, and a
 * click there would otherwise select the neighbor of the tile seen. */
long st_tiles_hit(const st_tiles *tiles, double x, double y)
{
    int px = (int)floor(x), py = (int)floor(y);
    long best = -1;
    size_t i;
    for (i = 0; i < tiles->count; i++) {
        const st_tile *t = &tiles->tiles[i];
        int x0, y0, x1, y1;
        st_rect_pixels(t->rect, &x0, &y0, &x1, &y1);
        if (px < x0 || px >= x1 || py < y0 || py >= y1) {
            continue;
        }
        /* The leaves cover each pixel once; a divided folder is only the
         * answer where none of its leaves was drawn. */
        if (t->leaf) {
            return (long)i;
        }
        if (best < 0 || t->depth > tiles->tiles[best].depth) {
            best = (long)i;
        }
    }
    return best;
}

long st_tiles_find(const st_tiles *tiles, uint32_t node, int small)
{
    size_t i;
    for (i = 0; i < tiles->count; i++) {
        const st_tile *t = &tiles->tiles[i];
        if (t->node == node && (t->count > 0) == (small != 0)) {
            return (long)i;
        }
    }
    return -1;
}

/* ---- shading ---------------------------------------------------------- */

/* Mostly ambient light so the colors stay calm, with a soft highlight
 * from the upper left. */
#define ST_AMBIENT 0.70
#define ST_DIFFUSE 0.36

void st_treemap_render(const st_tiles *tiles, uint8_t *pixels, int width, int height,
                       size_t stride, const double colors[][3])
{
    int x, y;
    /* a neutral ground under tiles too small to draw */
    for (y = 0; y < height; y++) {
        uint8_t *row = pixels + (size_t)y * stride;
        for (x = 0; x < width; x++) {
            row[x * 4 + 0] = 200;
            row[x * 4 + 1] = 200;
            row[x * 4 + 2] = 200;
            row[x * 4 + 3] = 255;
        }
    }
    const double lx = -1, ly = -1, lz = 10;
    const double ll = sqrt(lx * lx + ly * ly + lz * lz);
    size_t i;
    /* Only the cushions are shaded: what is inside a divided folder
     * covers it completely, so painting the folder too would only be
     * painted over, once per level, which made a folder thousands deep
     * take many seconds. */
    for (i = 0; i < tiles->count; i++) {
        const st_tile *t = &tiles->tiles[i];
        if (!t->leaf) {
            continue;
        }
        int x0, y0, x1, y1;
        st_rect_pixels(t->rect, &x0, &y0, &x1, &y1);
        if (x0 < 0) {
            x0 = 0;
        }
        if (y0 < 0) {
            y0 = 0;
        }
        if (x1 > width) {
            x1 = width;
        }
        if (y1 > height) {
            y1 = height;
        }
        if (x1 <= x0 || y1 <= y0) {
            continue;
        }
        const double *c = colors[t->kind < ST_KIND_COUNT ? t->kind : ST_KIND_OTHER];
        for (y = y0; y < y1; y++) {
            uint8_t *row = pixels + (size_t)y * stride;
            double py = y + 0.5;
            double ny = -(2 * t->surface[2] * py + t->surface[3]);
            for (x = x0; x < x1; x++) {
                double px = x + 0.5;
                double nx = -(2 * t->surface[0] * px + t->surface[1]);
                double cosa = (nx * lx + ny * ly + lz) / (sqrt(nx * nx + ny * ny + 1.0) * ll);
                if (cosa < 0) {
                    cosa = 0;
                }
                double light = ST_AMBIENT + ST_DIFFUSE * cosa;
                int k;
                for (k = 0; k < 3; k++) {
                    double v = c[k] * light * 255.0;
                    row[x * 4 + k] = (uint8_t)(v > 255 ? 255 : (v < 0 ? 0 : v));
                }
                row[x * 4 + 3] = 255;
            }
        }
    }
}
