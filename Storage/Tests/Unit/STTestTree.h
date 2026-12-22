/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Helpers the scanner tests share: a scratch folder of their own, files
 * of a given length, and the sizes the tests expect, taken from the
 * objects themselves with fstatat so they do not depend on the scanner.
 */

#ifndef STTestTree_h
#define STTestTree_h

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

typedef struct st_expect {
    uint64_t alloc;
    uint64_t apparent;
    uint64_t nodes;
    /* inodes already counted, so that hard links count once */
    ino_t seen[64];
    int seen_count;
} st_expect;

/* Counts one object (relative to dirfd) the way du does. */
__attribute__((unused)) static void st_expect_add(st_expect *e, int dirfd, const char *name)
{
    struct stat st;
    if (fstatat(dirfd, name, &st, AT_SYMLINK_NOFOLLOW) != 0) {
        fprintf(stderr, "cannot look at %s: %s\n", name, strerror(errno));
        return;
    }
    e->nodes++;
    if (!S_ISDIR(st.st_mode) && st.st_nlink > 1) {
        int i;
        for (i = 0; i < e->seen_count; i++) {
            if (e->seen[i] == st.st_ino) {
                return;
            }
        }
        if (e->seen_count < 64) {
            e->seen[e->seen_count++] = st.st_ino;
        }
    }
    e->alloc += (uint64_t)st.st_blocks * 512u;
    /* folders have no apparent size of their own, as du counts it */
    e->apparent += S_ISDIR(st.st_mode) ? 0 : (uint64_t)st.st_size;
}

/* Makes a file of "length" bytes of text below dirfd. */
__attribute__((unused)) static int st_make_file(int dirfd, const char *name, size_t length)
{
    int fd = openat(dirfd, name, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        return -1;
    }
    char block[4096];
    memset(block, 'x', sizeof block);
    size_t left = length;
    while (left > 0) {
        size_t n = left < sizeof block ? left : sizeof block;
        if (write(fd, block, n) != (ssize_t)n) {
            close(fd);
            return -1;
        }
        left -= n;
    }
    close(fd);
    return 0;
}

/* Makes a chain of up to "levels" folders named "d", one inside the
 * other, below the open folder "top" (which it closes), with a file of
 * "length" bytes at the bottom.  Returns how many levels the chain has,
 * or -1 when not even "top" takes the file.
 *
 * Some file systems, such as the overlays of container runners, refuse
 * any path longer than a fixed number of bytes from their root, a few
 * thousand levels down: a folder there can be made but not opened, and
 * a file cannot be made where a shorter name still fits.  The chain
 * then ends at the deepest folder that still takes the file, with no
 * empty folder below it; that still lies deeper than any path can name. */
__attribute__((unused)) static long st_make_chain(int top, size_t levels, const char *file,
                                                  size_t length)
{
    int d = top;
    size_t made = 0;
    while (made < levels) {
        int next = -1;
        if (mkdirat(d, "d", 0755) == 0) {
            next = openat(d, "d", O_RDONLY | O_DIRECTORY);
            if (next < 0) {
                int failure = errno;
                unlinkat(d, "d", AT_REMOVEDIR);
                errno = failure;
            }
        }
        if (next < 0) {
            fprintf(stderr, "# the chain stops at %zu levels: %s\n", made, strerror(errno));
            break;
        }
        close(d);
        d = next;
        made++;
    }
    while (st_make_file(d, file, length) != 0) {
        int failure = errno;
        unlinkat(d, file, 0);
        if (made == 0) {
            close(d);
            return -1;
        }
        int up = openat(d, "..", O_RDONLY | O_DIRECTORY);
        close(d);
        if (up < 0) {
            return -1;
        }
        d = up;
        unlinkat(d, "d", AT_REMOVEDIR);
        made--;
        fprintf(stderr, "# %.40s does not fit there (%s): the chain is %zu levels\n", file,
                strerror(failure), made);
    }
    close(d);
    return (long)made;
}

/* A fresh folder below the system's temporary folder, readable by all
 * (the unreadable-folder test reads it as another user). */
static char *st_make_scratch(const char *tag)
{
    const char *base = getenv("TMPDIR");
    if (base == NULL || *base == '\0') {
        base = "/tmp";
    }
    char *path = malloc(1024);
    snprintf(path, 1024, "%s/%s-XXXXXX", base, tag);
    if (mkdtemp(path) == NULL) {
        free(path);
        return NULL;
    }
    chmod(path, 0755);
    return path;
}

/* Removes a scratch tree; rm copes with depths that PATH_MAX does not. */
__attribute__((unused)) static void st_remove_scratch(const char *path)
{
    char command[1200];
    snprintf(command, sizeof command, "chmod -R u+rwx '%s' 2>/dev/null; rm -rf '%s'", path, path);
    if (system(command) != 0) {
        fprintf(stderr, "could not remove %s\n", path);
    }
}

#endif /* STTestTree_h */
