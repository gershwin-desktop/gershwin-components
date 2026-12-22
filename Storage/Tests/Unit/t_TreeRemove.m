/* t_TreeRemove.m - after something is moved to the trash, the tree loses
 * its size without a new scan; and the move itself, into a trash folder
 * the test makes (never the real one).  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "STScan.h"
#import "STTrash.h"
#include "STTestTree.h"

static NSString * const kToolDescription = @"Taking trashed items out of the tree";

static uint32_t child_named(st_scan *scan, uint32_t parent, const char *name)
{
    size_t len = strlen(name);
    uint32_t c;
    for (c = st_scan_node(scan, parent)->first_child; c != ST_NONE; c = st_scan_node(scan, c)->next_sibling) {
        st_node *n = st_scan_node(scan, c);
        if (n->name_len == len && memcmp(n->name, name, len) == 0) {
            return c;
        }
    }
    return ST_NONE;
}

/* Whether a scan's sizes match a fresh scan of the same tree, as it is on
 * disk now, for the root and the folder "name" in it. */
static int same_as_fresh(st_scan *scan, const char *root, const char *name)
{
    st_scan *fresh = st_scan_start(root, NULL);
    st_scan_wait(fresh);
    int same = st_scan_node(scan, 0)->alloc == st_scan_node(fresh, 0)->alloc
        && st_scan_node(scan, 0)->apparent == st_scan_node(fresh, 0)->apparent;
    if (name != NULL) {
        uint32_t a = child_named(scan, 0, name), b = child_named(fresh, 0, name);
        same = same && a != ST_NONE && b != ST_NONE
            && st_scan_node(scan, a)->alloc == st_scan_node(fresh, b)->alloc;
    }
    if (!same) {
        fprintf(stderr, "kept %llu, fresh %llu\n", (unsigned long long)st_scan_node(scan, 0)->alloc,
                (unsigned long long)st_scan_node(fresh, 0)->alloc);
    }
    st_scan_free(fresh);
    return same;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);
    char *root = st_make_scratch("t_TreeRemove");
    int r = open(root, O_RDONLY | O_DIRECTORY);
    mkdirat(r, "Projects", 0755);
    int p = openat(r, "Projects", O_RDONLY | O_DIRECTORY);
    mkdirat(p, "Old", 0755);
    int old = openat(p, "Old", O_RDONLY | O_DIRECTORY);
    st_make_file(old, "video.mkv", 900000);
    st_make_file(old, "notes.txt", 3000);
    st_make_file(p, "big.iso", 2000000);
    st_make_file(r, "small.txt", 100);
    close(old);
    close(p);

    st_scan *scan = st_scan_start(root, NULL);
    st_scan_wait(scan);
    uint32_t projects = child_named(scan, 0, "Projects");
    uint32_t oldNode = child_named(scan, projects, "Old");
    uint32_t iso = child_named(scan, projects, "big.iso");
    uint64_t rootAlloc = st_scan_node(scan, 0)->alloc;
    uint64_t rootApparent = st_scan_node(scan, 0)->apparent;
    uint32_t rootItems = st_scan_node(scan, 0)->items;
    uint64_t projectsAlloc = st_scan_node(scan, projects)->alloc;
    uint64_t isoAlloc = st_scan_node(scan, iso)->alloc;

    PASS(st_scan_remove(scan, iso) == 0, "a file is taken out");
    PASS(st_scan_node(scan, 0)->alloc == rootAlloc - isoAlloc, "the root loses its size");
    PASS(st_scan_node(scan, 0)->apparent == rootApparent - 2000000, "and its length");
    PASS(st_scan_node(scan, projects)->alloc == projectsAlloc - isoAlloc, "so does its folder");
    PASS(st_scan_node(scan, 0)->items == rootItems - 1, "one item fewer");
    PASS(child_named(scan, projects, "big.iso") == ST_NONE, "it is no longer listed");
    PASS(st_scan_node(scan, iso)->flags & ST_FLAG_REMOVED, "it is marked as taken out");

    uint32_t largest[8];
    uint32_t n = st_scan_largest_files(scan, 0, largest, 8);
    int listed = 0;
    uint32_t i;
    for (i = 0; i < n; i++) {
        listed |= largest[i] == iso;
    }
    PASS(!listed && n == 3, "it is gone from the largest files too");

    uint64_t oldAlloc = st_scan_node(scan, oldNode)->alloc;
    PASS(st_scan_remove(scan, oldNode) == 0, "a folder is taken out");
    PASS(st_scan_node(scan, 0)->items == rootItems - 4, "with everything in it");
    PASS(st_scan_node(scan, 0)->alloc == rootAlloc - isoAlloc - oldAlloc, "and all its size");
    PASS(st_scan_remove(scan, oldNode) == -1, "something taken out cannot be taken out again");
    PASS(st_scan_remove(scan, 0) == -1, "the root cannot be taken out");
    uint32_t kids[4];
    PASS(st_scan_children(scan, projects, kids, 4) == 0, "the folder is empty now");
    st_scan_free(scan);


    /* A file with three names, two in "hard" and one beside it: taking
     * out names frees nothing until the last one goes, and the sizes stay
     * those of the tree on disk whichever name the scan counted. */
    char *links = st_make_scratch("t_TreeRemoveLinks");
    int lr = open(links, O_RDONLY | O_DIRECTORY);
    mkdirat(lr, "hard", 0755);
    int hd = openat(lr, "hard", O_RDONLY | O_DIRECTORY);
    st_make_file(hd, "orig.bin", 500000);
    linkat(hd, "orig.bin", hd, "link1.bin", 0);
    linkat(hd, "orig.bin", lr, "link2.bin", 0);
    mkdirat(lr, "pair", 0755);
    int pd = openat(lr, "pair", O_RDONLY | O_DIRECTORY);
    st_make_file(pd, "p1.bin", 300000);
    linkat(pd, "p1.bin", lr, "p2.bin", 0);
    st_make_file(lr, "other.txt", 7000);
    st_scan *ls = st_scan_start(links, NULL);
    st_scan_wait(ls);
    uint32_t hard = child_named(ls, 0, "hard");
    uint32_t names[3] = { child_named(ls, hard, "orig.bin"), child_named(ls, hard, "link1.bin"),
                          child_named(ls, 0, "link2.bin") };
    int dirs[3] = { hd, hd, lr };
    const char *files[3] = { "orig.bin", "link1.bin", "link2.bin" };
    uint64_t fileAlloc = 0;
    for (i = 0; i < 3; i++) {
        fileAlloc += st_scan_node(ls, names[i])->alloc;
    }
    PASS(fileAlloc >= 500000, "the file is counted once (%llu)", (unsigned long long)fileAlloc);
    int left;
    for (left = 3; left > 0; left--) {
        /* the name that carries the size goes first, the hard case */
        int k = -1;
        for (i = 0; i < 3; i++) {
            if (names[i] != ST_NONE && (k < 0 || st_scan_node(ls, names[i])->alloc > 0)) {
                k = (int)i;
            }
        }
        uint64_t frees = st_scan_removal_frees(ls, names[k]);
        PASS(frees == (left > 1 ? 0 : fileAlloc), "taking out %s with %d names left frees %llu", files[k],
             left - 1, (unsigned long long)frees);
        PASS(st_scan_remove(ls, names[k]) == 0 && unlinkat(dirs[k], files[k], 0) == 0, "%s is taken out",
             files[k]);
        PASS(same_as_fresh(ls, links, "hard"), "the sizes stay those on disk, the folder's too");
        names[k] = ST_NONE;
    }
    close(hd);

    /* a folder whose file keeps a name outside it */
    uint32_t pair = child_named(ls, 0, "pair");
    struct stat pst;
    fstatat(lr, "pair", &pst, AT_SYMLINK_NOFOLLOW);
    uint64_t own = (uint64_t)pst.st_blocks * 512u;
    PASS(st_scan_removal_frees(ls, pair) == own, "a folder whose file has a name elsewhere frees only itself");
    PASS(st_scan_remove(ls, pair) == 0, "the folder is taken out");
    unlinkat(pd, "p1.bin", 0);
    close(pd);
    unlinkat(lr, "pair", AT_REMOVEDIR);
    PASS(same_as_fresh(ls, links, NULL), "the sizes still match the disk");
    uint32_t p2 = child_named(ls, 0, "p2.bin");
    PASS(st_scan_node(ls, p2)->alloc > 0 && st_scan_removal_frees(ls, p2) == st_scan_node(ls, p2)->alloc,
         "the name left now frees the file");
    uint32_t other = child_named(ls, 0, "other.txt");
    PASS(st_scan_removal_frees(ls, other) == st_scan_node(ls, other)->alloc, "a file of one name frees its size");
    st_scan_free(ls);
    close(lr);
    st_remove_scratch(links);
    free(links);

    /* the trash names */
    BOOL (^taken)(NSString *) = ^BOOL(NSString *name) {
        return [name isEqual: @"Movie.mkv"] || [name isEqual: @"Movie_copy.mkv"] || [name isEqual: @"Notes"];
    };
    PASS_EQUAL(STTrashNameFor(@"Song.mp3", taken), @"Song.mp3", "a free name is kept");
    PASS_EQUAL(STTrashNameFor(@"Movie.mkv", taken), @"Movie_copy2.mkv", "taken names count up");
    PASS_EQUAL(STTrashNameFor(@"Notes", taken), @"Notes_copy", "a name without an extension");

    /* moving into a trash folder of the test's own */
    NSString *trash = [NSString stringWithFormat: @"%s/Trash", root];
    st_make_file(r, "gone.txt", 10);
    st_make_file(r, "\xe9t\xe9.txt", 10);
    NSString *reason = nil;
    NSData *bytes = [NSData dataWithBytes: root length: strlen(root)];
    NSMutableData *path = [bytes mutableCopy];
    [path appendBytes: "/gone.txt" length: 9];
    PASS(STMoveToTrash(path, trash, &reason), "a file moves to the trash");
    PASS([[NSFileManager defaultManager] fileExistsAtPath: [trash stringByAppendingPathComponent: @"gone.txt"]],
         "and is found there");
    PASS(faccessat(r, "gone.txt", F_OK, AT_SYMLINK_NOFOLLOW) != 0, "and not where it was");
    [path release];

    path = [bytes mutableCopy];
    [path appendBytes: "/\xe9t\xe9.txt" length: 9];
    PASS(STMoveToTrash(path, trash, &reason), "a file whose name is not UTF-8 moves too");
    int t = openat(r, "Trash", O_RDONLY | O_DIRECTORY);
    PASS(t >= 0 && faccessat(t, "\xe9t\xe9.txt", F_OK, AT_SYMLINK_NOFOLLOW) == 0, "with its name unchanged");
    close(t);
    [path release];

    path = [bytes mutableCopy];
    [path appendBytes: "/missing" length: 8];
    reason = nil;
    PASS(!STMoveToTrash(path, trash, &reason) && [reason length] > 0, "a missing file says why it did not move");
    PASS(!STPathExists(path), "and is known to be gone, so it can leave the tree");
    PASS(STPathExists([NSData dataWithBytes: root length: strlen(root)]), "while what is there is there");
    [path release];

    /* what is in the Trash already never moves again */
    path = [[trash dataUsingEncoding: NSUTF8StringEncoding] mutableCopy];
    reason = nil;
    PASS(!STMoveToTrash(path, trash, &reason), "the Trash itself is not moved into the Trash");
    PASS([reason isEqual: @"It is already in the Trash."], "which says so plainly (%s)", [reason UTF8String]);
    [path appendBytes: "/gone.txt" length: 9];
    reason = nil;
    PASS(!STMoveToTrash(path, trash, &reason) && [reason isEqual: @"It is already in the Trash."],
         "nor is what is in it");
    PASS([[NSFileManager defaultManager] fileExistsAtPath: [trash stringByAppendingPathComponent: @"gone.txt"]],
         "which stays where it is");
    [path release];
    PASS(STIsInTrash([NSData dataWithBytes: root length: strlen(root)], trash) == NO,
         "a folder that holds the Trash is not in it");

    close(r);
    st_remove_scratch(root);
    free(root);
    [arp release];
    return 0;
}
