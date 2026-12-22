/* t_Treemap.m - the squarified layout: rectangles tile the area exactly,
 * never overlap, stay close to squares, and cope with tiny and empty
 * items; the tiles of a scanned folder; the shading.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "STTreemap.h"
#include "STKind.h"
#include "STTestTree.h"

#include <math.h>
#include <time.h>

static NSString * const kToolDescription = @"Squarified treemap layout";

static int inside(st_rect r, st_rect b)
{
    double e = 1e-9;
    return r.w >= 0 && r.h >= 0 && r.x >= b.x - e && r.y >= b.y - e
        && r.x + r.w <= b.x + b.w + e && r.y + r.h <= b.y + b.h + e;
}

static double overlap(st_rect a, st_rect b)
{
    double w = fmin(a.x + a.w, b.x + b.w) - fmax(a.x, b.x);
    double h = fmin(a.y + a.h, b.y + b.h) - fmax(a.y, b.y);
    return (w > 0 && h > 0) ? w * h : 0;
}

static double seconds_now(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

/* The area of the tiles drawn as cushions; they cover the view exactly
 * when nothing is left out. */
static double leaf_area(const st_tiles *tiles)
{
    double sum = 0;
    size_t i;
    for (i = 0; i < tiles->count; i++) {
        if (tiles->tiles[i].leaf) {
            sum += tiles->tiles[i].rect.w * tiles->tiles[i].rect.h;
        }
    }
    return sum;
}

/* Builds and shades a scan's picture as the view does; returns the
 * seconds it took. */
static double picture_time(st_scan *scan, st_rect area, st_tiles *tiles)
{
    int w = (int)area.w, h = (int)area.h;
    uint8_t *pixels = calloc((size_t)w * h, 4);
    double colors[ST_KIND_COUNT][3];
    int k;
    for (k = 0; k < ST_KIND_COUNT; k++) {
        colors[k][0] = colors[k][1] = colors[k][2] = 0.5;
    }
    double start = seconds_now();
    st_treemap_build(scan, 0, area, 64.0, tiles);
    st_treemap_render(tiles, pixels, w, h, (size_t)w * 4, (const double (*)[3])colors);
    double took = seconds_now() - start;
    free(pixels);
    return took;
}

/* A chain of "depth" folders, one inside the other, with a picture at
 * the bottom. */
static void make_chain(const char *root, int depth)
{
    int fd = open(root, O_RDONLY | O_DIRECTORY);
    mkdirat(fd, "chain", 0755);
    int cur = openat(fd, "chain", O_RDONLY | O_DIRECTORY);
    close(fd);
    int i;
    for (i = 0; i < depth && cur >= 0; i++) {
        int next = -1;
        if (mkdirat(cur, "d", 0755) == 0) {
            next = openat(cur, "d", O_RDONLY | O_DIRECTORY);
            if (next < 0) {
                unlinkat(cur, "d", AT_REMOVEDIR);
            }
        }
        if (next < 0) {
            /* Some container file systems refuse to go on a few
               thousand levels down; the chain ends where it could be
               opened, with the picture at its bottom all the same. */
            fprintf(stderr, "chain stopped at %d\n", i);
            break;
        }
        close(cur);
        cur = next;
    }
    if (cur >= 0) {
        st_make_file(cur, "bottom.jpg", 100000);
        close(cur);
    }
}

static double aspect(st_rect r)
{
    if (r.w <= 0 || r.h <= 0) {
        return 1;
    }
    return r.w > r.h ? r.w / r.h : r.h / r.w;
}

/* Checks a layout; returns the worst aspect ratio, or -1 when broken. */
static double check(const double *sizes, size_t n, st_rect b, const char *what)
{
    st_rect *out = calloc(n, sizeof *out);
    st_squarify(sizes, n, b, out);
    double total = 0, area = 0, worst = 1, overlaps = 0;
    int allInside = 1, proportional = 1, finite = 1;
    size_t i, j;
    for (i = 0; i < n; i++) {
        total += sizes[i];
    }
    for (i = 0; i < n; i++) {
        double a = out[i].w * out[i].h;
        finite &= isfinite(out[i].x) && isfinite(out[i].y) && isfinite(out[i].w) && isfinite(out[i].h);
        allInside &= inside(out[i], b);
        area += a;
        double want = total > 0 ? sizes[i] / total * b.w * b.h : 0;
        if (fabs(a - want) > 1e-6 * b.w * b.h + 1e-9) {
            proportional = 0;
        }
        if (sizes[i] > 0 && sizes[i] / total > 1e-4) {
            worst = fmax(worst, aspect(out[i]));
        }
        for (j = i + 1; j < n; j++) {
            overlaps += overlap(out[i], out[j]);
        }
    }
    free(out);
    PASS(finite, "%s: all numbers are finite", what);
    PASS(allInside, "%s: every rectangle lies inside", what);
    PASS(proportional, "%s: each area matches its size", what);
    if (total > 0) {
        PASS(fabs(area - b.w * b.h) < 1e-6 * b.w * b.h, "%s: together they cover the area exactly", what);
    }
    PASS(overlaps < 1e-6 * b.w * b.h, "%s: no two overlap", what);
    return worst;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    /* the example of the paper: 6 6 4 3 2 2 1 in a 6 by 4 rectangle */
    double paper[] = { 6, 6, 4, 3, 2, 2, 1 };
    st_rect b = { 0, 0, 6, 4 };
    double worst = check(paper, 7, b, "the paper's example");
    PASS(worst <= 3.0, "its tiles are close to square (worst %.2f)", worst);

    /* many random sizes in a wide area */
    double *random = malloc(1000 * sizeof *random);
    size_t i;
    srand(42);
    for (i = 0; i < 1000; i++) {
        random[i] = (double)(rand() % 100000 + 1);
    }
    for (i = 0; i < 1000; i++) {
        size_t k;
        for (k = i + 1; k < 1000; k++) {
            if (random[k] > random[i]) {
                double t = random[i];
                random[i] = random[k];
                random[k] = t;
            }
        }
    }
    st_rect wide = { 10, 20, 1200, 300 };
    worst = check(random, 1000, wide, "1000 random sizes");
    PASS(worst < 6.0, "they stay reasonably square (worst %.2f)", worst);

    /* one huge item and many tiny ones */
    double tiny[200];
    tiny[0] = 1e12;
    for (i = 1; i < 200; i++) {
        tiny[i] = 1;
    }
    check(tiny, 200, (st_rect){ 0, 0, 800, 600 }, "tiny items next to a huge one");

    /* empty items and nothing at all */
    double zeros[] = { 5, 3, 0, 0 };
    st_rect out[4];
    st_squarify(zeros, 4, (st_rect){ 0, 0, 100, 100 }, out);
    PASS(out[2].w * out[2].h == 0 && out[3].w * out[3].h == 0, "empty items get no area");
    double none[] = { 0, 0 };
    st_squarify(none, 2, (st_rect){ 0, 0, 100, 100 }, out);
    PASS(out[0].w * out[0].h == 0 && isfinite(out[0].x), "all-empty sizes give empty tiles");
    double single[] = { 7 };
    st_squarify(single, 1, (st_rect){ 3, 4, 50, 20 }, out);
    PASS(out[0].x == 3 && out[0].y == 4 && out[0].w == 50 && out[0].h == 20, "a single item fills it all");

    /* the tiles of a scanned folder */
    char *root = st_make_scratch("t_Treemap");
    int r = open(root, O_RDONLY | O_DIRECTORY);
    mkdirat(r, "Music", 0755);
    int m = openat(r, "Music", O_RDONLY | O_DIRECTORY);
    char name[32];
    for (i = 0; i < 30; i++) {
        snprintf(name, sizeof name, "song%zu.mp3", i);
        st_make_file(m, name, 40000 + i * 1000);
    }
    close(m);
    st_make_file(r, "photo.jpg", 300000);
    st_make_file(r, "film.mkv", 600000);
    close(r);
    st_scan *scan = st_scan_start(root, NULL);
    st_scan_wait(scan);

    st_tiles tiles = { 0 };
    st_rect area = { 0, 0, 400, 300 };
    PASS(st_treemap_build(scan, 0, area, 4.0, &tiles) == 0, "a folder's treemap is built");
    double topArea = 0;
    int songs = 0, kindsRight = 1;
    for (i = 0; i < tiles.count; i++) {
        st_tile *t = &tiles.tiles[i];
        if (t->depth == 0) {
            topArea += t->rect.w * t->rect.h;
        }
        if (t->depth == 1 && t->leaf) {
            songs++;
            kindsRight &= t->kind == ST_KIND_MUSIC;
        }
    }
    PASS(fabs(topArea - 400 * 300) < 1e-6, "its top tiles cover the view");
    PASS(songs == 30 && kindsRight, "the songs inside the folder are tiles of their own, as music");

    long hit = st_tiles_hit(&tiles, 200, 150);
    PASS(hit >= 0 && tiles.tiles[hit].leaf, "a point finds the innermost tile under it");
    st_rect hr = tiles.tiles[hit].rect;
    PASS(200 >= hr.x && 200 <= hr.x + hr.w && 150 >= hr.y && 150 <= hr.y + hr.h, "which contains the point");
    PASS(st_tiles_hit(&tiles, 500, 500) == -1, "outside the view nothing is hit");

    uint8_t *pixels = calloc(400 * 300, 4);
    double colors[ST_KIND_COUNT][3];
    for (i = 0; i < ST_KIND_COUNT; i++) {
        colors[i][0] = 0.4;
        colors[i][1] = 0.6;
        colors[i][2] = 0.8;
    }
    st_treemap_render(&tiles, pixels, 400, 300, 400 * 4, (const double (*)[3])colors);
    int painted = 1, varies = 0;
    uint8_t first = pixels[0];
    for (i = 0; i < 400 * 300; i++) {
        painted &= pixels[i * 4 + 3] == 255;
        varies |= pixels[i * 4] != first;
    }
    PASS(painted, "every pixel is painted");
    PASS(varies, "the cushions are shaded");
    free(pixels);

    /* All the folder's space is drawn, small files included. */
    PASS(fabs(leaf_area(&tiles) - 400 * 300) < 1e-6, "the cushions cover the view, nothing is left out");

    /* A chain of folders thousands deep: the picture is quick, since each
     * pixel is shaded once, not once per level. */
    char *deep = st_make_scratch("t_TreemapDeep");
    make_chain(deep, 5000);
    st_scan *chain = st_scan_start(deep, NULL);
    st_scan_wait(chain);
    st_tiles chainTiles = { 0 };
    double took = picture_time(chain, (st_rect){ 0, 0, 800, 600 }, &chainTiles);
    PASS(took < 1.0, "a folder 5000 deep is drawn in under a second (%.2f s)", took);
    long bottom = st_tiles_hit(&chainTiles, 400, 300);
    PASS(bottom >= 0 && chainTiles.tiles[bottom].kind == ST_KIND_PICTURES,
         "the picture at the bottom is what the point finds, colored as a picture");
    st_tiles_free(&chainTiles);
    st_scan_free(chain);
    st_remove_scratch(deep);
    free(deep);

    /* Thousands of small files in one folder: too small for tiles of
     * their own, they are drawn together, colored by their kind. */
    char *many = st_make_scratch("t_TreemapMany");
    int mr = open(many, O_RDONLY | O_DIRECTORY);
    mkdirat(mr, "Photos", 0755);
    int pf = openat(mr, "Photos", O_RDONLY | O_DIRECTORY);
    for (i = 0; i < 3000; i++) {
        snprintf(name, sizeof name, "img%zu.jpg", i);
        st_make_file(pf, name, 4096);
    }
    close(pf);
    mkdirat(mr, "Tunes", 0755);
    int tf = openat(mr, "Tunes", O_RDONLY | O_DIRECTORY);
    for (i = 0; i < 3; i++) {
        snprintf(name, sizeof name, "tune%zu.mp3", i);
        st_make_file(tf, name, 4096);
    }
    close(tf);
    close(mr);
    st_scan *manyScan = st_scan_start(many, NULL);
    st_scan_wait(manyScan);
    st_tiles manyTiles = { 0 };
    st_rect small = { 0, 0, 200, 150 };
    took = picture_time(manyScan, small, &manyTiles);
    PASS(took < 1.0, "3000 small files are drawn quickly (%.2f s)", took);
    PASS(fabs(leaf_area(&manyTiles) - 200 * 150) < 1e-6, "they cover their folder's space");
    long group = -1;
    for (i = 0; i < manyTiles.count; i++) {
        if (manyTiles.tiles[i].count > 0) {
            group = (long)i;
        }
    }
    PASS(group >= 0 && manyTiles.tiles[group].count > 2900 && manyTiles.tiles[group].leaf,
         "the small files are one tile that says how many they are (%u)",
         group >= 0 ? manyTiles.tiles[group].count : 0);
    PASS(group >= 0 && manyTiles.tiles[group].kind == ST_KIND_PICTURES, "colored as the pictures they are");
    PASS(group >= 0 && manyTiles.tiles[group].bytes > 2900ull * 4096, "and knows their size");
    long hitGroup = -1;
    if (group >= 0) {
        st_rect gr = manyTiles.tiles[group].rect;
        hitGroup = st_tiles_hit(&manyTiles, gr.x + gr.w / 2, gr.y + gr.h / 2);
    }
    PASS(hitGroup == group, "the pointer finds that tile");
    int tunesMusic = 0;
    for (i = 0; i < manyTiles.count; i++) {
        st_node *tn = st_scan_node(manyScan, manyTiles.tiles[i].node);
        if (manyTiles.tiles[i].count == 0 && tn->name_len == 5 && memcmp(tn->name, "Tunes", 5) == 0) {
            tunesMusic = manyTiles.tiles[i].leaf && manyTiles.tiles[i].kind == ST_KIND_MUSIC;
        }
    }
    PASS(tunesMusic, "a folder too small to divide is colored by what it holds");
    st_tiles_free(&manyTiles);
    st_scan_free(manyScan);
    st_remove_scratch(many);
    free(many);

    /* The Trash is one item: one tile, never divided, and its files are
     * not offered among the largest files. */
    char *home = st_make_scratch("t_TreemapTrash");
    int hr0 = open(home, O_RDONLY | O_DIRECTORY);
    mkdirat(hr0, ".Trash", 0755);
    int trd = openat(hr0, ".Trash", O_RDONLY | O_DIRECTORY);
    st_make_file(trd, "big_copy.jpg", 800000);
    st_make_file(trd, "other.mp3", 300000);
    close(trd);
    st_make_file(hr0, "kept.txt", 200000);
    close(hr0);
    st_scan *hs = st_scan_start(home, NULL);
    st_scan_wait(hs);
    uint32_t trashNode = ST_NONE, c;
    for (c = st_scan_node(hs, 0)->first_child; c != ST_NONE; c = st_scan_node(hs, c)->next_sibling) {
        if (st_scan_node(hs, c)->name_len == 6 && memcmp(st_scan_node(hs, c)->name, ".Trash", 6) == 0) {
            trashNode = c;
        }
    }
    st_scan_mark_trash(hs, trashNode);
    st_tiles trashTiles = { 0 };
    st_treemap_build(hs, 0, (st_rect){ 0, 0, 400, 300 }, 16.0, &trashTiles);
    int trashTile = 0, inside = 0;
    for (i = 0; i < trashTiles.count; i++) {
        if (trashTiles.tiles[i].node == trashNode) {
            trashTile = trashTiles.tiles[i].leaf && trashTiles.tiles[i].kind == ST_KIND_OTHER;
        } else if (trashTiles.tiles[i].count == 0 && st_scan_is_below(hs, trashTiles.tiles[i].node, trashNode)) {
            inside++;
        }
    }
    PASS(trashTile && inside == 0, "the Trash is one tile, nothing of it drawn apart");
    uint32_t found[4];
    uint32_t nfound = st_scan_largest_files(hs, 0, found, 4);
    PASS(nfound == 1 && !st_scan_is_below(hs, found[0], trashNode), "its files are not among the largest files");
    st_tiles_free(&trashTiles);
    st_scan_free(hs);
    st_remove_scratch(home);
    free(home);

    st_tiles_free(&tiles);
    st_scan_free(scan);
    st_remove_scratch(root);
    free(root);
    free(random);
    [arp release];
    return 0;
}
