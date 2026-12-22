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
