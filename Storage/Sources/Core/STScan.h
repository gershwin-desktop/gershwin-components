/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The scanner: reads a folder and everything below it on the same disk
 * into one compact tree, with several threads at once.
 *
 * Plain C (no Foundation) so that it can be tested and benchmarked
 * without a display, and so that a million files cost a million small
 * records rather than a million objects.  Every node lives in one array;
 * names are kept as the raw bytes the file system gave, in a separate
 * arena, so names that are not valid UTF-8 are never lost.
 *
 * Sizes are counted the way the disk counts them ("allocated": blocks
 * times 512) and as the files say ("apparent": the length).  A file
 * with several hard links is counted once; the other links get size 0.
 */

#ifndef STScan_h
#define STScan_h

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ST_NONE ((uint32_t)0xFFFFFFFFu)

enum {
    ST_TYPE_FILE = 0,
    ST_TYPE_DIR = 1,
    ST_TYPE_LINK = 2,
    ST_TYPE_OTHER = 3
};

enum {
    ST_FLAG_UNREADABLE = 1 << 0, /* a folder whose contents could not be read */
    ST_FLAG_LINK_SEEN = 1 << 1,  /* another name of a file counted elsewhere */
    ST_FLAG_REMOVED = 1 << 2,    /* taken out of the tree (moved to the trash) */
    ST_FLAG_EXEC = 1 << 3,       /* a program (executable regular file) */
    ST_FLAG_DONE = 1 << 4,       /* a folder that has been read completely */
    ST_FLAG_TRASH = 1 << 5       /* the Trash: shown as one item */
};

typedef struct st_node {
    uint64_t alloc;        /* bytes on disk, with everything below for folders */
    uint64_t apparent;     /* bytes by length of the files below (a folder
                              itself has none, as du counts it) */
    int64_t mtime;         /* last change, seconds since 1970 */
    const char *name;      /* raw bytes, not terminated; see name_len */
    uint32_t parent;       /* ST_NONE for the root */
    uint32_t first_child;  /* ST_NONE when there is none */
    uint32_t next_sibling; /* ST_NONE when there is none */
    uint32_t items;        /* files and folders below (folders only) */
    uint32_t link_next;    /* the next name of the same file in the tree,
                              in a ring; ST_NONE for a file of one name */
    uint16_t name_len;
    uint8_t type;          /* ST_TYPE_* */
    uint8_t flags;         /* ST_FLAG_* */
} st_node;

typedef enum {
    ST_STATE_RUNNING = 0,
    ST_STATE_DONE = 1,
    ST_STATE_CANCELLED = 2,
    ST_STATE_FAILED = 3    /* the starting folder could not be opened */
} st_state;

typedef struct st_scan st_scan;

typedef struct st_scan_options {
    int threads;           /* 0 picks a number from the processor count */
    int skip_system;       /* 1: leave out /proc, /sys, /dev and the like
                              when the scan starts at the root folder */
} st_scan_options;

/* Starts reading "path" in the background and returns at once; NULL only
 * when memory runs out.  A folder that cannot be opened still gives a
 * scan, in ST_STATE_FAILED. */
st_scan *st_scan_start(const char *path, const st_scan_options *options);

/* Asks the threads to stop; returns at once.  The tree read so far stays. */
void st_scan_cancel(st_scan *scan);

/* Waits until the threads are finished (done or cancelled). */
void st_scan_wait(st_scan *scan);

st_state st_scan_state(st_scan *scan);

/* The errno of a failed start, or 0. */
int st_scan_error(st_scan *scan);

/* Frees everything; cancels and waits first when still running. */
void st_scan_free(st_scan *scan);

/* While the scan runs, the threads change the tree.  Everything below
 * that reads or changes nodes must be called between lock and unlock
 * until st_scan_state is no longer ST_STATE_RUNNING. */
void st_scan_lock(st_scan *scan);
void st_scan_unlock(st_scan *scan);

/* The root is always node 0. */
uint32_t st_scan_count(st_scan *scan);
st_node *st_scan_node(st_scan *scan, uint32_t index);

/* Folders that could not be read, files that vanished or could not be
 * looked at while reading. */
uint64_t st_scan_problems(st_scan *scan);

/* The folder a thread read most recently (for "Reading ..."). */
uint32_t st_scan_current(st_scan *scan);

/* Writes the path of a node, relative to the root's own path given at
 * start, as raw bytes into buf (terminated); returns the full length it
 * needs, which can be more than size (then buf holds a cut path). */
size_t st_scan_path(st_scan *scan, uint32_t index, char *buf, size_t size);

/* The children of a folder, largest first (ties by name bytes); returns
 * how many there are and writes up to "max" of them. */
uint32_t st_scan_children(st_scan *scan, uint32_t index, uint32_t *out, uint32_t max);

/* Takes a node out of the tree, as when it has been moved to the trash:
 * its sizes and items are taken off every folder above it.  A file in it
 * that keeps another name in the tree (a hard link) still takes its
 * space, so its size moves to that name.  Returns 0, or -1 for the root
 * or a node already taken out. */
int st_scan_remove(st_scan *scan, uint32_t index);

/* Marks the node of the Trash folder: what is in it is already on its way
 * out, so it is drawn as one item and none of it counts among the
 * largest files.  The caller holds the lock. */
void st_scan_mark_trash(st_scan *scan, uint32_t index);

/* The space taking a node out would free: its size, less the files in it
 * that keep a name elsewhere in the tree (hard links), which stay. */
uint64_t st_scan_removal_frees(st_scan *scan, uint32_t index);

/* The largest files (not folders) below "index", largest first; returns
 * how many it wrote. */
uint32_t st_scan_largest_files(st_scan *scan, uint32_t index, uint32_t *out, uint32_t max);

/* Whether "index" is "ancestor" or lies below it. */
int st_scan_is_below(st_scan *scan, uint32_t index, uint32_t ancestor);

#ifdef __cplusplus
}
#endif

#endif /* STScan_h */
