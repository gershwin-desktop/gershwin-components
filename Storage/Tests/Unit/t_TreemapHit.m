/* t_TreemapHit.m - a click on the treemap finds the tile drawn under the
 * pointer, on every pixel and at every point inside a pixel, also on the
 * edges between tiles and deep inside folders; and the outline of a
 * selected item lies exactly on that item's own pixels, never on the
 * tile of a folder that holds it.  Headless.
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

static NSString * const kToolDescription = @"Treemap clicks find the tile drawn there";

/* An odd size, so that the tile edges fall between pixels; tiles below
 * MIN_AREA square pixels are not divided, as in the application. */
#define W 157
#define H 113
#define MIN_AREA 64.0

/* Folders inside folders down to a few files, sizes that do not divide
 * evenly, and a folder of many small files drawn as one tile. */
static void make_tree(const char *root)
{
    int r = open(root, O_RDONLY | O_DIRECTORY);
    mkdirat(r, "Big", 0755);
    int big = openat(r, "Big", O_RDONLY | O_DIRECTORY);
    st_make_file(big, "huge.mkv", 800000);
    mkdirat(big, "Inner", 0755);
    int inner = openat(big, "Inner", O_RDONLY | O_DIRECTORY);
    st_make_file(inner, "mid.jpg", 410000);
    mkdirat(inner, "Deep", 0755);
    int deep = openat(inner, "Deep", O_RDONLY | O_DIRECTORY);
    st_make_file(deep, "a.mp3", 230000);
    st_make_file(deep, "b.mp3", 150000);
    st_make_file(deep, "c.mp3", 70000);
    close(deep);
    close(inner);
    close(big);
    mkdirat(r, "Small", 0755);
    int small = openat(r, "Small", O_RDONLY | O_DIRECTORY);
    char name[32];
    int i;
    for (i = 0; i < 300; i++) {
        snprintf(name, sizeof name, "f%d.txt", i);
        st_make_file(small, name, 1000 + i * 7);
    }
    st_make_file(small, "one.jpg", 200000);
    close(small);
    for (i = 0; i < 7; i++) {
        snprintf(name, sizeof name, "loose%d.iso", i);
        st_make_file(r, name, 33000 + i * 41000);
    }
    close(r);
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    char *root = st_make_scratch("t_TreemapHit");
    make_tree(root);
    st_scan *scan = st_scan_start(root, NULL);
    st_scan_wait(scan);
    st_tiles tiles = { 0 };
    PASS(st_treemap_build(scan, 0, (st_rect){ 0, 0, W, H }, MIN_AREA, &tiles) == 0, "the picture is laid out");

    /* Which leaf the renderer paints on each pixel: each leaf alone, in
     * black on the gray ground. */
    long *owner = malloc(sizeof *owner * W * H);
    int *painted = calloc(W * H, sizeof *painted);
    uint8_t *pixels = malloc(W * H * 4);
    double black[ST_KIND_COUNT][3] = { { 0 } };
    size_t i;
    int p;
    for (p = 0; p < W * H; p++) {
        owner[p] = -1;
    }
    for (i = 0; i < tiles.count; i++) {
        if (!tiles.tiles[i].leaf) {
            continue;
        }
        st_tiles one = { &tiles.tiles[i], 1, 1 };
        st_treemap_render(&one, pixels, W, H, W * 4, (const double (*)[3])black);
        for (p = 0; p < W * H; p++) {
            if (pixels[p * 4] == 0) {
                owner[p] = (long)i;
                painted[p]++;
            }
        }
    }
    int once = 1;
    for (p = 0; p < W * H; p++) {
        once &= painted[p] == 1;
    }
    PASS(once, "every pixel is painted by exactly one tile");

    /* Events come at pixel corners or, scaled, inside pixels: each point
     * of a pixel must find the tile painted on it. */
    static const double offsets[] = { 0.0, 0.25, 0.5, 0.999 };
    int wrong = 0, notLeaf = 0;
    int x, y, k;
    for (y = 0; y < H; y++) {
        for (x = 0; x < W; x++) {
            for (k = 0; k < 4; k++) {
                long hit = st_tiles_hit(&tiles, x + offsets[k], y + offsets[k]);
                if (hit != owner[y * W + x]) {
                    wrong++;
                }
                if (hit >= 0 && !tiles.tiles[hit].leaf) {
                    notLeaf++;
                }
            }
        }
    }
    PASS(wrong == 0, "a point finds the tile painted under it, on edges too (%d points wrong)", wrong);
    PASS(notLeaf == 0, "and never a folder that holds that tile (%d points)", notLeaf);
    PASS(st_tiles_hit(&tiles, W, 0) == -1 && st_tiles_hit(&tiles, -0.5, 3) == -1
             && st_tiles_hit(&tiles, 3, H + 0.25) == -1,
         "outside the picture nothing is found");

    /* The outline of a selected item: the item's own tile, whose pixels
     * are exactly those painted for it. */
    int outlineWrong = 0, outlined = 0;
    for (i = 0; i < tiles.count; i++) {
        const st_tile *t = &tiles.tiles[i];
        if (!t->leaf) {
            continue;
        }
        int x0, y0, x1, y1, own = 0, inBox = 0;
        st_rect_pixels(t->rect, &x0, &y0, &x1, &y1);
        for (p = 0; p < W * H; p++) {
            if (owner[p] == (long)i) {
                own++;
                int px = p % W, py = p / W;
                inBox += px >= x0 && px < x1 && py >= y0 && py < y1;
            }
        }
        if (own == 0) {
            continue;
        }
        outlined++;
        if (st_tiles_find(&tiles, t->node, t->count > 0) != (long)i || inBox != own
            || own != (x1 - x0) * (y1 - y0)) {
            outlineWrong++;
        }
    }
    PASS(outlined > 10 && outlineWrong == 0,
         "a selected item is outlined on its own pixels (%d of %d wrong)", outlineWrong, outlined);

    /* A file three folders down: the click finds the file itself. */
    uint32_t a = ST_NONE;
    for (i = 0; i < tiles.count; i++) {
        st_node *n = st_scan_node(scan, tiles.tiles[i].node);
        if (tiles.tiles[i].count == 0 && n->name_len == 5 && memcmp(n->name, "a.mp3", 5) == 0) {
            a = tiles.tiles[i].node;
        }
    }
    long at = a != ST_NONE ? st_tiles_find(&tiles, a, 0) : -1;
    long clicked = -1;
    if (at >= 0) {
        int x0, y0, x1, y1;
        st_rect_pixels(tiles.tiles[at].rect, &x0, &y0, &x1, &y1);
        clicked = st_tiles_hit(&tiles, x0, y0);
    }
    PASS(at >= 0 && clicked == at && tiles.tiles[at].depth == 3,
         "a file deep inside folders is found itself, not the folder holding it");

    /* The small files of a folder are one tile of their own: selecting
     * them outlines that tile, selecting the folder outlines the folder.
     * (The shown folder's own small files have no folder tile.) */
    long group = -1;
    for (i = 0; i < tiles.count; i++) {
        if (tiles.tiles[i].count > 0 && tiles.tiles[i].node != 0) {
            group = (long)i;
        }
    }
    long folder = group >= 0 ? st_tiles_find(&tiles, tiles.tiles[group].node, 0) : -1;
    PASS(group >= 0 && st_tiles_find(&tiles, tiles.tiles[group].node, 1) == group && folder >= 0
             && folder != group,
         "the small files and their folder are told apart");

    free(owner);
    free(painted);
    free(pixels);
    st_tiles_free(&tiles);
    st_scan_free(scan);
    st_remove_scratch(root);
    free(root);
    [arp release];
    return 0;
}
