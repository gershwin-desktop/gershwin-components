/* t_Scan.m - the scanner's totals on a generated tree: sparse files, hard
 * links, symbolic link loops, an unreadable folder, a chain of 5000
 * folders, 100000 small files and names that are not UTF-8.  The expected
 * totals are taken by the test itself from each object it made; they are
 * also compared with du when GNU du is there.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "STScan.h"
#include "STTestTree.h"

#include <pwd.h>
#include <sys/time.h>
#include <sys/wait.h>

static NSString * const kToolDescription = @"Scanner totals on a generated tree";

#define DEEP_LEVELS 5000

/* How deep the chain could be made: some container file systems refuse
   to go on a few thousand levels down, which is still far deeper than
   any path can name, so the test reads what was made. */
static size_t gDeepMade = DEEP_LEVELS;
#define MANY_FILES 100000

static double now(void)
{
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (double)tv.tv_sec + (double)tv.tv_usec / 1e6;
}

/* The node of "name" among the children of "parent", or ST_NONE. */
static uint32_t child_named(st_scan *scan, uint32_t parent, const char *name)
{
    size_t len = strlen(name);
    uint32_t c = st_scan_node(scan, parent)->first_child;
    while (c != ST_NONE) {
        st_node *n = st_scan_node(scan, c);
        if (n->name_len == len && memcmp(n->name, name, len) == 0) {
            return c;
        }
        c = n->next_sibling;
    }
    return ST_NONE;
}

/* Builds the tree below root and counts what it made into "all" and,
 * leaving out the inside of the locked folder, into "outside". */
static int build_tree(const char *root, st_expect *all, st_expect *outside)
{
    int r = open(root, O_RDONLY | O_DIRECTORY);
    if (r < 0) {
        return -1;
    }

    /* plain files of telling lengths */
    mkdirat(r, "plain", 0755);
    int plain = openat(r, "plain", O_RDONLY | O_DIRECTORY);
    static const size_t lengths[] = { 0, 1, 4095, 4096, 4097, 100000, 3000000 };
    char name[64];
    size_t i;
    for (i = 0; i < sizeof lengths / sizeof lengths[0]; i++) {
        snprintf(name, sizeof name, "file%zu", i);
        st_make_file(plain, name, lengths[i]);
    }

    /* a sparse file: 200 MB long, one block written in the middle */
    int fd = openat(r, "sparse.img", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        if (ftruncate(fd, 200 * 1000 * 1000) != 0 || pwrite(fd, "data", 4, 100 * 1000 * 1000) != 4) {
            fprintf(stderr, "sparse file not made\n");
        }
        close(fd);
    }

    /* hard links: three names in one folder and one in another */
    mkdirat(r, "links", 0755);
    int links = openat(r, "links", O_RDONLY | O_DIRECTORY);
    st_make_file(links, "a", 50000);
    linkat(links, "a", links, "b", 0);
    linkat(links, "a", links, "c", 0);
    linkat(links, "a", plain, "also-a", 0);

    /* symbolic links that loop or lead nowhere */
    mkdirat(r, "loop", 0755);
    int loop = openat(r, "loop", O_RDONLY | O_DIRECTORY);
    symlinkat(".", loop, "self");
    symlinkat("..", loop, "up");
    symlinkat("y", loop, "x");
    symlinkat("x", loop, "y");
    symlinkat("/", loop, "root");

    /* names that are not UTF-8, and the longest name allowed */
    st_make_file(r, "caf\xe9.txt", 1234);
    mkdirat(r, "\xff\xfe-folder", 0755);
    int odd = openat(r, "\xff\xfe-folder", O_RDONLY | O_DIRECTORY);
    st_make_file(odd, "\x80\x81\x82", 777);
    char longname[256];
    memset(longname, 'n', 255);
    longname[255] = '\0';
    st_make_file(r, longname, 10);

    /* a folder nobody may read, with a file inside */
    mkdirat(r, "locked", 0755);
    int locked = openat(r, "locked", O_RDONLY | O_DIRECTORY);
    st_make_file(locked, "secret", 20000);

    /* many small files in one folder */
    mkdirat(r, "many", 0755);
    int many = openat(r, "many", O_RDONLY | O_DIRECTORY);
    for (i = 0; i < MANY_FILES; i++) {
        snprintf(name, sizeof name, "f%zu", i);
        st_make_file(many, name, (i % 7) * 100);
    }

    /* a chain of folders deeper than any path can name */
    mkdirat(r, "deep", 0755);
    int d = openat(r, "deep", O_RDONLY | O_DIRECTORY);
    for (i = 0; i < DEEP_LEVELS; i++) {
        mkdirat(d, "d", 0755);
        int next = openat(d, "d", O_RDONLY | O_DIRECTORY);
        close(d);
        d = next;
        if (d < 0) {
            fprintf(stderr, "deep chain stopped at %zu\n", i);
            gDeepMade = i;
            break;
        }
    }
    if (d >= 0) {
        st_make_file(d, "bottom.txt", 5000);
        close(d);
    }

    /* Everything exists; now count it as it is (folders have grown). */
    st_expect *both[2] = { all, outside };
    int k;
    for (k = 0; k < 2; k++) {
        st_expect *e = both[k];
        st_expect_add(e, AT_FDCWD, root);
        st_expect_add(e, r, "plain");
        for (i = 0; i < sizeof lengths / sizeof lengths[0]; i++) {
            snprintf(name, sizeof name, "file%zu", i);
            st_expect_add(e, plain, name);
        }
        st_expect_add(e, plain, "also-a");
        st_expect_add(e, r, "sparse.img");
        st_expect_add(e, r, "links");
        st_expect_add(e, links, "a");
        st_expect_add(e, links, "b");
        st_expect_add(e, links, "c");
        st_expect_add(e, r, "loop");
        st_expect_add(e, loop, "self");
        st_expect_add(e, loop, "up");
        st_expect_add(e, loop, "x");
        st_expect_add(e, loop, "y");
        st_expect_add(e, loop, "root");
        st_expect_add(e, r, "caf\xe9.txt");
        st_expect_add(e, r, "\xff\xfe-folder");
        st_expect_add(e, odd, "\x80\x81\x82");
        st_expect_add(e, r, longname);
        st_expect_add(e, r, "locked");
        if (e == all) {
            st_expect_add(e, locked, "secret");
        }
        st_expect_add(e, r, "many");
        for (i = 0; i < MANY_FILES; i++) {
            snprintf(name, sizeof name, "f%zu", i);
            st_expect_add(e, many, name);
        }
        st_expect_add(e, r, "deep");
        d = openat(r, "deep", O_RDONLY | O_DIRECTORY);
        size_t level;
        for (level = 0; level < DEEP_LEVELS && d >= 0; level++) {
            st_expect_add(e, d, "d");
            int next = openat(d, "d", O_RDONLY | O_DIRECTORY);
            close(d);
            d = next;
        }
        if (d >= 0) {
            st_expect_add(e, d, "bottom.txt");
            close(d);
        }
    }

    fchmod(locked, 0);
    close(locked);
    close(many);
    close(odd);
    close(loop);
    close(links);
    close(plain);
    close(r);
    return 0;
}

/* The apparent sizes of the folders themselves: GNU du before 9.4 counts
   them in its apparent total, later versions do not.  0 without GNU find. */
static uint64_t folder_sizes(const char *root)
{
    char command[1400];
    snprintf(command, sizeof command,
             "find '%s' -xdev -type d -printf '%%s\\n' 2>/dev/null"
             " | awk '{ s += $1 } END { printf \"%%.0f\\n\", s }'", root);
    FILE *p = popen(command, "r");
    if (p == NULL) {
        return 0;
    }
    unsigned long long total = 0;
    if (fscanf(p, "%llu", &total) != 1) {
        total = 0;
    }
    pclose(p);
    return total;
}

/* Whether du is GNU du: the BSD ones take -B and other options too, with
   other meanings, so only GNU du's totals can be compared. */
static int du_is_gnu(void)
{
    FILE *p = popen("du --version 2>/dev/null", "r");
    if (p == NULL) {
        return 0;
    }
    char line[256] = "";
    if (fgets(line, sizeof line, p) == NULL) {
        line[0] = '\0';
    }
    pclose(p);
    return strstr(line, "GNU") != NULL;
}

/* GNU du's totals, or 0 when there is no GNU du. */
static uint64_t du_total(const char *root, int apparent)
{
    if (!du_is_gnu()) {
        return 0;
    }
    char command[1400];
    snprintf(command, sizeof command, "du -sx -B1 %s '%s' 2>/dev/null",
             apparent ? "--apparent-size" : "", root);
    FILE *p = popen(command, "r");
    if (p == NULL) {
        return 0;
    }
    unsigned long long total = 0;
    if (fscanf(p, "%llu", &total) != 1) {
        total = 0;
    }
    pclose(p);
    return total;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);
    char *root = st_make_scratch("t_Scan");
    PASS(root != NULL, "a scratch folder is made");
    if (root == NULL) {
        [arp release];
        return 0;
    }

    st_expect all, outside;
    memset(&all, 0, sizeof all);
    memset(&outside, 0, sizeof outside);
    PASS(build_tree(root, &all, &outside) == 0, "the tree is made");

    /* Root reads the locked folder anyway; others do not. */
    int canReadLocked = geteuid() == 0;
    st_expect *expected = canReadLocked ? &all : &outside;

    double t0 = now();
    st_scan *scan = st_scan_start(root, NULL);
    PASS(scan != NULL, "a scan starts");
    st_scan_wait(scan);
    double elapsed = now() - t0;
    printf("# scanned %u nodes in %.3f s\n", st_scan_count(scan), elapsed);

    PASS(st_scan_state(scan) == ST_STATE_DONE, "the scan finishes");
    st_node *top = st_scan_node(scan, 0);
    PASS(top->alloc == expected->alloc, "allocated total matches (%llu, expected %llu)",
         (unsigned long long)top->alloc, (unsigned long long)expected->alloc);
    PASS(top->apparent == expected->apparent, "apparent total matches (%llu, expected %llu)",
         (unsigned long long)top->apparent, (unsigned long long)expected->apparent);
    PASS(st_scan_count(scan) == expected->nodes, "every object has one node (%u, expected %llu)",
         st_scan_count(scan), (unsigned long long)expected->nodes);
    PASS(top->items + 1 == expected->nodes, "the root counts every item below it");

    uint64_t duAlloc = du_total(root, 0);
    uint64_t duApparent = du_total(root, 1);
    if (duAlloc > 0) {
        PASS(duAlloc == top->alloc, "du agrees on the allocated total (%llu)",
             (unsigned long long)duAlloc);
        uint64_t folders = folder_sizes(root);
        PASS(duApparent == top->apparent
             || (folders > 0 && duApparent == top->apparent + folders),
             "du agrees on the apparent total (%llu, folders %llu)",
             (unsigned long long)duApparent, (unsigned long long)folders);
    }

    /* sparse: long, but small on disk */
    uint32_t sparse = child_named(scan, 0, "sparse.img");
    PASS(sparse != ST_NONE, "the sparse file is there");
    if (sparse != ST_NONE) {
        st_node *n = st_scan_node(scan, sparse);
        PASS(n->apparent == 200 * 1000 * 1000, "its length is its apparent size");
        PASS(n->alloc < 1024 * 1024, "only its written blocks count on disk");
    }

    /* hard links: one name carries the size */
    uint32_t links = child_named(scan, 0, "links");
    uint32_t plain = child_named(scan, 0, "plain");
    int carriers = 0, seen = 0;
    const char *names[] = { "a", "b", "c" };
    int k;
    for (k = 0; k < 3; k++) {
        st_node *n = st_scan_node(scan, child_named(scan, links, names[k]));
        carriers += n->alloc > 0;
        seen += (n->flags & ST_FLAG_LINK_SEEN) != 0;
    }
    st_node *alsoA = st_scan_node(scan, child_named(scan, plain, "also-a"));
    carriers += alsoA->alloc > 0;
    seen += (alsoA->flags & ST_FLAG_LINK_SEEN) != 0;
    PASS(carriers == 1 && seen == 3, "four names of one file count once");

    /* symbolic links are not followed */
    uint32_t loop = child_named(scan, 0, "loop");
    PASS(st_scan_node(scan, loop)->items == 5, "the loop folder holds just its five links");
    uint32_t self = child_named(scan, loop, "self");
    PASS(self != ST_NONE && st_scan_node(scan, self)->type == ST_TYPE_LINK
         && st_scan_node(scan, self)->first_child == ST_NONE, "a link to its own folder is not entered");

    /* names are kept as bytes */
    PASS(child_named(scan, 0, "caf\xe9.txt") != ST_NONE, "a Latin-1 name is kept as it is");
    uint32_t odd = child_named(scan, 0, "\xff\xfe-folder");
    PASS(odd != ST_NONE && child_named(scan, odd, "\x80\x81\x82") != ST_NONE,
         "a folder and file with invalid UTF-8 names are read");

    /* the deep chain is read to the bottom */
    uint32_t d = child_named(scan, 0, "deep");
    int depth = 0;
    while (d != ST_NONE) {
        uint32_t next = child_named(scan, d, "d");
        if (next == ST_NONE) {
            break;
        }
        d = next;
        depth++;
    }
    PASS(gDeepMade * 2 > 4096, "the chain is deeper than any path can name (%zu levels)",
         gDeepMade);
    PASS((size_t)depth == gDeepMade, "all %zu levels are read (%d)", gDeepMade, depth);
    PASS(child_named(scan, d, "bottom.txt") != ST_NONE, "the file at the bottom is found");
    char *pathBuf = malloc(20000);
    size_t pathLen = st_scan_path(scan, child_named(scan, d, "bottom.txt"), pathBuf, 20000);
    PASS(pathLen == strlen(root) + strlen("/deep") + gDeepMade * 2 + strlen("/bottom.txt"),
         "the path of the bottom file is longer than any the system takes, and right");
    free(pathBuf);

    /* the many files */
    uint32_t many = child_named(scan, 0, "many");
    PASS(st_scan_node(scan, many)->items == MANY_FILES, "all %d small files are counted", MANY_FILES);

    /* children come largest first */
    uint32_t kids[64];
    uint32_t n = st_scan_children(scan, 0, kids, 64);
    int ordered = 1;
    uint32_t j;
    for (j = 1; j < n && j < 64; j++) {
        if (st_scan_node(scan, kids[j - 1])->alloc < st_scan_node(scan, kids[j])->alloc) {
            ordered = 0;
        }
    }
    PASS(n == 10 && ordered, "the root's ten children come largest first");

    /* largest files */
    uint32_t big[3];
    uint32_t bigCount = st_scan_largest_files(scan, 0, big, 3);
    PASS(bigCount == 3 && st_scan_node(scan, big[0])->alloc >= st_scan_node(scan, big[1])->alloc
         && st_scan_node(scan, big[0])->type == ST_TYPE_FILE, "the largest files come largest first");

    st_scan_free(scan);

    /* As an ordinary user the locked folder cannot be read: its contents
     * are left out and it is reported as a problem.  Root becomes nobody
     * for this in a child process. */
    int fds[2];
    if (pipe(fds) == 0) {
        pid_t pid = fork();
        if (pid == 0) {
            close(fds[0]);
            if (geteuid() == 0) {
                struct passwd *pw = getpwnam("nobody");
                uid_t uid = pw ? pw->pw_uid : 65534;
                gid_t gid = pw ? pw->pw_gid : 65534;
                if (setgid(gid) != 0 || setuid(uid) != 0) {
                    _exit(2);
                }
            }
            st_scan *s = st_scan_start(root, NULL);
            st_scan_wait(s);
            unsigned long long result[3] = { st_scan_node(s, 0)->alloc, st_scan_node(s, 0)->apparent,
                                             st_scan_problems(s) };
            uint32_t lockedNode = child_named(s, 0, "locked");
            int flagged = lockedNode != ST_NONE && (st_scan_node(s, lockedNode)->flags & ST_FLAG_UNREADABLE);
            if (!flagged) {
                result[2] = 0;
            }
            if (write(fds[1], result, sizeof result) != sizeof result) {
                _exit(3);
            }
            _exit(0);
        }
        close(fds[1]);
        unsigned long long result[3] = { 0, 0, 0 };
        ssize_t got = read(fds[0], result, sizeof result);
        close(fds[0]);
        int status = 0;
        waitpid(pid, &status, 0);
        PASS(got == sizeof result, "the scan as an ordinary user reports back");
        PASS(result[0] == outside.alloc && result[1] == outside.apparent,
             "an unreadable folder counts only itself (%llu, expected %llu)", result[0],
             (unsigned long long)outside.alloc);
        PASS(result[2] >= 1, "and is reported as a problem");
    }

    /* Starting points that are no folders */
    st_scan *missing = st_scan_start("/nonexistent/storage-test", NULL);
    st_scan_wait(missing);
    PASS(st_scan_state(missing) == ST_STATE_FAILED && st_scan_error(missing) == ENOENT,
         "a missing folder fails with ENOENT");
    st_scan_free(missing);

    char filePath[1100];
    snprintf(filePath, sizeof filePath, "%s/plain/file1", root);
    st_scan *notDir = st_scan_start(filePath, NULL);
    st_scan_wait(notDir);
    PASS(st_scan_state(notDir) == ST_STATE_FAILED && st_scan_error(notDir) == ENOTDIR,
         "a file is no folder to scan");
    st_scan_free(notDir);

    /* Items of the same size come in the order people count in: song2
     * before song10, whatever the case. */
    char *songs = st_make_scratch("t_ScanOrder");
    int sd = open(songs, O_RDONLY | O_DIRECTORY);
    const char *songNames[] = { "song10.mp3", "song2.mp3", "Song3.mp3", "song1.mp3", "song02b.mp3" };
    const char *order[] = { "song1.mp3", "song2.mp3", "song02b.mp3", "Song3.mp3", "song10.mp3" };
    size_t q;
    for (q = 0; q < 5; q++) {
        st_make_file(sd, songNames[q], 5000);
    }
    close(sd);
    st_scan *ss = st_scan_start(songs, NULL);
    st_scan_wait(ss);
    uint32_t skids[8], files[8];
    uint32_t nk = st_scan_children(ss, 0, skids, 8);
    uint32_t nf = st_scan_largest_files(ss, 0, files, 8);
    int inOrder = nk == 5 && nf == 5;
    for (q = 0; inOrder && q < 5; q++) {
        st_node *a = st_scan_node(ss, skids[q]), *b = st_scan_node(ss, files[q]);
        inOrder = a->name_len == strlen(order[q]) && memcmp(a->name, order[q], a->name_len) == 0 && a == b;
        if (!inOrder) {
            printf("# at %zu: %.*s\n", q, (int)a->name_len, a->name);
        }
    }
    PASS(inOrder, "equal sizes are listed song1, song2, song02b, Song3, song10, in both lists");
    st_scan_free(ss);
    st_remove_scratch(songs);
    free(songs);

    st_remove_scratch(root);
    free(root);
    [arp release];
    return 0;
}
