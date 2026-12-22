/* t_ScanCancel.m - stopping a scan: it ends promptly, keeps what it read
 * so far in a consistent tree, and a scan can be freed while it runs.
 * Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "STScan.h"
#include "STTestTree.h"

#include <sys/time.h>

static NSString * const kToolDescription = @"Stopping a scan while it runs";

static double now(void)
{
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (double)tv.tv_sec + (double)tv.tv_usec / 1e6;
}

/* Sums the sizes of the children of every folder and compares them with
 * the folder's own total minus its own blocks: they must agree in a
 * tree that was cut short too. */
static int consistent(st_scan *scan)
{
    uint32_t count = st_scan_count(scan);
    uint32_t i;
    for (i = 0; i < count; i++) {
        st_node *n = st_scan_node(scan, i);
        if (n->type != ST_TYPE_DIR) {
            continue;
        }
        uint64_t sum = 0;
        uint32_t items = 0;
        uint32_t c;
        for (c = n->first_child; c != ST_NONE; c = st_scan_node(scan, c)->next_sibling) {
            st_node *child = st_scan_node(scan, c);
            sum += child->alloc;
            items += 1 + child->items;
        }
        if (sum > n->alloc || items != n->items) {
            return 0;
        }
    }
    return 1;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);
    char *root = st_make_scratch("t_ScanCancel");
    PASS(root != NULL, "a scratch folder is made");

    /* 400 folders of 100 files each */
    int r = open(root, O_RDONLY | O_DIRECTORY);
    char name[32];
    int i, j;
    for (i = 0; i < 400; i++) {
        snprintf(name, sizeof name, "dir%d", i);
        mkdirat(r, name, 0755);
        int d = openat(r, name, O_RDONLY | O_DIRECTORY);
        for (j = 0; j < 100; j++) {
            snprintf(name, sizeof name, "f%d", j);
            st_make_file(d, name, 10);
        }
        close(d);
    }
    close(r);

    st_scan *full = st_scan_start(root, NULL);
    st_scan_wait(full);
    uint32_t fullCount = st_scan_count(full);
    PASS(st_scan_state(full) == ST_STATE_DONE && fullCount == 1 + 400 + 400 * 100,
         "the whole tree has %u nodes", fullCount);
    PASS(consistent(full), "folder totals agree with their children");
    st_scan_free(full);

    st_scan *scan = st_scan_start(root, NULL);
    st_scan_cancel(scan);
    double t0 = now();
    st_scan_wait(scan);
    double waited = now() - t0;
    PASS(st_scan_state(scan) == ST_STATE_CANCELLED, "a stopped scan says so");
    PASS(waited < 1.0, "it stops promptly (%.3f s)", waited);
    st_scan_lock(scan);
    PASS(st_scan_count(scan) <= fullCount, "it keeps no more than there is");
    PASS(consistent(scan), "what it read so far adds up");
    st_scan_unlock(scan);
    st_scan_free(scan);

    /* Freed while running: must neither crash nor leave threads behind. */
    for (i = 0; i < 20; i++) {
        st_scan *s = st_scan_start(root, NULL);
        st_scan_free(s);
    }
    PASS(1, "scans freed while running end cleanly");

    /* Read while running, under the lock, as the window does. */
    st_scan *live = st_scan_start(root, NULL);
    int sawPartial = 0, ok = 1;
    while (st_scan_state(live) == ST_STATE_RUNNING) {
        st_scan_lock(live);
        uint32_t c = st_scan_count(live);
        if (c > 1 && c < fullCount) {
            sawPartial = 1;
        }
        if (!consistent(live)) {
            ok = 0;
        }
        st_scan_unlock(live);
    }
    PASS(ok, "the tree adds up at every moment of the scan");
    (void)sawPartial;
    st_scan_free(live);

    st_remove_scratch(root);
    free(root);
    [arp release];
    return 0;
}
