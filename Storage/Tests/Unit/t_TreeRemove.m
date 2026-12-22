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
    [path release];

    close(r);
    st_remove_scratch(root);
    free(root);
    [arp release];
    return 0;
}
