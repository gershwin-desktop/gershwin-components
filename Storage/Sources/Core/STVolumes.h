/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The disks worth offering: the mounted file systems a person keeps
 * files on, without the system's own bookkeeping mounts, network shares,
 * the same disk mounted twice, or the small boot partitions.
 */

#ifndef STVolumes_h
#define STVolumes_h

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct st_mount {
    char device[256];   /* what is mounted, e.g. /dev/sda1 */
    char path[1024];    /* where */
    char type[64];      /* file system type */
    uint64_t total;     /* bytes; 0 when not known */
    uint64_t used;      /* bytes in use, counted as df does */
    uint64_t available; /* bytes free for an ordinary user */
    uint64_t dev;       /* st_dev of the mount point, to find duplicates */
} st_mount;

/* Smaller file systems are system partitions, not disks for files. */
#define ST_VOLUME_MIN_BYTES (1024ull * 1024ull * 1024ull)

/* Fills in total, used and available from statvfs counts in "unit"
 * bytes.  Used is what is not free and available what a user may still
 * write, as df counts them: the blocks kept back for the system count as
 * neither, so used plus available can be less than the total. */
void st_mount_set_sizes(st_mount *mount, uint64_t blocks, uint64_t bfree, uint64_t bavail, uint64_t unit);

/* The size of the disk holding "path" and what a user may still write
 * on it, in bytes.  Returns 0, or -1 with both 0 when it cannot be read. */
int st_volume_space(const char *path, uint64_t *total, uint64_t *available);

/* Whether a mount, by itself, is a disk to offer. */
int st_volume_is_offered(const st_mount *mount);

/* Keeps the offered mounts of "mounts" in place, drops duplicates (same
 * dev: the shortest path wins), and puts the one holding "home" first
 * and the rest by path.  Returns the new count. */
size_t st_volumes_filter(st_mount *mounts, size_t count, const char *home);

/* Reads the system's mount table with sizes; returns a malloc'd array
 * (caller frees) and its length in *count, not yet filtered. */
st_mount *st_volumes_read(size_t *count);

#ifdef __cplusplus
}
#endif

#endif /* STVolumes_h */
