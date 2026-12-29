/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "STVolumes.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/statvfs.h>

#if defined(__linux__)
#include <mntent.h>
#else
#include <sys/param.h>
#include <sys/mount.h>
#include <sys/ucred.h>
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs: getmntinfo() fills struct statvfs,
 * which has the same f_mntonname, f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#endif

/* File systems that hold no files of the user: the kernel's views of
 * itself, memory disks, package images and containers. */
static const char *const kSystemTypes[] = {
    "autofs", "binfmt_misc", "bpf", "cgroup", "cgroup2", "configfs", "debugfs", "devfs",
    "devpts", "devtmpfs", "efivarfs", "fdescfs", "fusectl", "hugetlbfs", "kernfs", "linprocfs",
    "linsysfs", "mfs", "mqueue", "nsfs", "nullfs", "overlay", "proc", "procfs", "pstore",
    "ptyfs", "ramfs", "rpc_pipefs", "securityfs", "squashfs", "sysfs", "tmpfs", "tracefs",
    "unionfs", NULL
};

/* Shares on other computers: slow to read, and their space is not ours. */
static const char *const kNetworkTypes[] = {
    "9p", "afs", "ceph", "cifs", "davfs", "glusterfs", "ncpfs", "nfs", "nfs4", "smb3",
    "smbfs", "sshfs", NULL
};

/* Places where only the system mounts things. */
static const char *const kSystemPlaces[] = {
    "/proc", "/sys", "/dev", "/run", "/snap", "/boot", "/var/lib/docker",
    "/var/lib/containers", "/var/snap", NULL
};

static int in_list(const char *value, const char *const *list)
{
    int i;
    for (i = 0; list[i]; i++) {
        if (strcmp(value, list[i]) == 0) {
            return 1;
        }
    }
    return 0;
}

/* Whether "path" is "place" or lies below it. */
static int is_below(const char *path, const char *place)
{
    size_t n = strlen(place);
    if (n == 1 && place[0] == '/') {
        return path[0] == '/';
    }
    return strncmp(path, place, n) == 0 && (path[n] == '\0' || path[n] == '/');
}

int st_volume_is_offered(const st_mount *m)
{
    if (in_list(m->type, kSystemTypes) || in_list(m->type, kNetworkTypes)) {
        return 0;
    }
    if (strncmp(m->type, "fuse.", 5) == 0) {
        /* user-space file systems are nearly all network or archive views */
        return 0;
    }
    /* removable disks are mounted below /run/media on some systems */
    if (!is_below(m->path, "/run/media")) {
        int i;
        for (i = 0; kSystemPlaces[i]; i++) {
            if (is_below(m->path, kSystemPlaces[i])) {
                return 0;
            }
        }
    }
    return m->total >= ST_VOLUME_MIN_BYTES;
}

static int by_place(const void *a, const void *b)
{
    const st_mount *x = a, *y = b;
    return strcmp(x->path, y->path);
}

size_t st_volumes_filter(st_mount *mounts, size_t count, const char *home)
{
    size_t kept = 0, i, j;
    for (i = 0; i < count; i++) {
        if (st_volume_is_offered(&mounts[i])) {
            mounts[kept++] = mounts[i];
        }
    }
    /* the same disk mounted twice: keep the shortest place */
    for (i = 0; i < kept; i++) {
        for (j = i + 1; j < kept;) {
            if (mounts[j].dev == mounts[i].dev) {
                if (strlen(mounts[j].path) < strlen(mounts[i].path)) {
                    mounts[i] = mounts[j];
                }
                memmove(&mounts[j], &mounts[j + 1], (kept - j - 1) * sizeof *mounts);
                kept--;
            } else {
                j++;
            }
        }
    }
    qsort(mounts, kept, sizeof *mounts, by_place);
    /* the disk holding the home folder: the deepest place it lies below */
    if (home != NULL) {
        size_t best = kept, bestLen = 0;
        for (i = 0; i < kept; i++) {
            size_t n = strlen(mounts[i].path);
            if (is_below(home, mounts[i].path) && (best == kept || n > bestLen)) {
                best = i;
                bestLen = n;
            }
        }
        if (best < kept && best > 0) {
            st_mount first = mounts[best];
            memmove(&mounts[1], &mounts[0], best * sizeof *mounts);
            mounts[0] = first;
        }
    }
    return kept;
}

static int add_mount(st_mount **list, size_t *count, size_t *cap, const char *device,
                     const char *path, const char *type)
{
    if (*count == *cap) {
        size_t ncap = *cap ? *cap * 2 : 32;
        st_mount *grown = realloc(*list, ncap * sizeof *grown);
        if (grown == NULL) {
            return -1;
        }
        *list = grown;
        *cap = ncap;
    }
    st_mount *m = &(*list)[(*count)++];
    memset(m, 0, sizeof *m);
    snprintf(m->device, sizeof m->device, "%s", device);
    snprintf(m->path, sizeof m->path, "%s", path);
    snprintf(m->type, sizeof m->type, "%s", type);
    /* Sizes only for those that may be offered: asking a hung network
     * share would block. */
    if (in_list(type, kNetworkTypes) || strncmp(type, "fuse.", 5) == 0 || in_list(type, kSystemTypes)) {
        return 0;
    }
    struct statvfs vfs;
    if (statvfs(path, &vfs) == 0) {
        uint64_t unit = vfs.f_frsize ? (uint64_t)vfs.f_frsize : (uint64_t)vfs.f_bsize;
        st_mount_set_sizes(m, (uint64_t)vfs.f_blocks, (uint64_t)vfs.f_bfree, (uint64_t)vfs.f_bavail, unit);
    }
    struct stat st;
    if (stat(path, &st) == 0) {
        m->dev = (uint64_t)st.st_dev;
    }
    return 0;
}

void st_mount_set_sizes(st_mount *mount, uint64_t blocks, uint64_t bfree, uint64_t bavail, uint64_t unit)
{
    /* Some file systems report more free blocks than they have; never
     * let that turn into an enormous unsigned used size. */
    if (bfree > blocks) {
        bfree = blocks;
    }
    mount->total = blocks * unit;
    mount->used = (blocks - bfree) * unit;
    mount->available = bavail * unit;
}

st_mount *st_volumes_read(size_t *count)
{
    st_mount *list = NULL;
    size_t cap = 0;
    *count = 0;
#if defined(__linux__)
    FILE *f = setmntent("/proc/self/mounts", "r");
    if (f == NULL) {
        f = setmntent("/etc/mtab", "r");
    }
    if (f == NULL) {
        return NULL;
    }
    struct mntent *e;
    while ((e = getmntent(f)) != NULL) {
        if (add_mount(&list, count, &cap, e->mnt_fsname, e->mnt_dir, e->mnt_type) != 0) {
            break;
        }
    }
    endmntent(f);
#else
    struct statfs *fs = NULL;
    int n = getmntinfo(&fs, MNT_NOWAIT);
    int m;
    for (m = 0; m < n; m++) {
        if (add_mount(&list, count, &cap, fs[m].f_mntfromname, fs[m].f_mntonname,
                      fs[m].f_fstypename) != 0) {
            break;
        }
    }
#endif
    /* In a chroot, or a jail, the root folder is often not in the table;
     * it is the disk the system runs from, so it is always offered. */
    size_t i;
    for (i = 0; i < *count; i++) {
        if (strcmp(list[i].path, "/") == 0) {
            break;
        }
    }
    if (i == *count) {
        add_mount(&list, count, &cap, "/", "/", "root");
    }
    return list;
}

int st_volume_space(const char *path, uint64_t *total, uint64_t *available)
{
    struct statvfs vfs;
    *total = 0;
    *available = 0;
    if (statvfs(path, &vfs) != 0) {
        return -1;
    }
    /* counted as for the disks page, so both bars agree */
    st_mount m;
    uint64_t unit = vfs.f_frsize ? (uint64_t)vfs.f_frsize : (uint64_t)vfs.f_bsize;
    st_mount_set_sizes(&m, (uint64_t)vfs.f_blocks, (uint64_t)vfs.f_bfree, (uint64_t)vfs.f_bavail, unit);
    *total = m.total;
    *available = m.available;
    return 0;
}
