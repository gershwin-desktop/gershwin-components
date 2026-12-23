/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * How the scan works
 *
 * Folders wait on one shared stack.  A thread takes a folder, opens it
 * relative to its parent's open descriptor (never by path, so moved
 * folders and paths longer than PATH_MAX do not matter), reads every
 * entry with fstatat into a private buffer, and then, holding the lock
 * once, appends the entries to the node array, adds their sizes to every
 * folder above, and pushes the subfolders.  Reading the disk happens
 * outside the lock, so the threads overlap where it counts.
 *
 * Each folder that still has subfolders waiting keeps its descriptor
 * open in a small "handle" until the last one is opened, then closes it.
 * Because the stack is taken from the top, the scan goes deep first and
 * only a few handles are open at a time.  Should a tree be so bushy and
 * deep that too many would be open, a handle is closed early and opened
 * again later from its own parent, checking that it is still the same
 * folder (device and inode), like the first time.
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include "STScan.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#ifndef O_CLOEXEC
#define O_CLOEXEC 0
#endif
#ifndef O_DIRECTORY
#define O_DIRECTORY 0
#endif
#ifndef O_NOFOLLOW
#define O_NOFOLLOW 0
#endif

#define ST_MAX_THREADS 16
#define ST_ARENA_BLOCK (1024 * 1024)

/* An open folder whose subfolders are still waiting to be opened. */
typedef struct st_handle {
    struct st_handle *parent; /* to open this one again; kept alive by refs */
    DIR *dir;                 /* NULL while closed early */
    const char *name;         /* in the arena; for opening it again */
    uint16_t name_len;
    dev_t dev;
    ino_t ino;
    uint32_t waiting;         /* subfolders not yet opened */
    uint32_t refs;            /* waiting + child handles alive */
} st_handle;

typedef struct st_item {
    st_handle *parent;  /* NULL for the root */
    uint32_t node;
    const char *name;
    uint16_t name_len;
    dev_t dev;
    ino_t ino;
} st_item;

typedef struct st_arena_block {
    struct st_arena_block *next;
    size_t used;
    char data[];
} st_arena_block;

typedef struct st_link {
    ino_t ino;
    uint32_t node;
} st_link;

struct st_scan {
    pthread_mutex_t lock;
    pthread_cond_t wake;
    pthread_t threads[ST_MAX_THREADS];
    int thread_count;
    volatile int cancel;
    int busy;          /* threads reading a folder */
    int finished;      /* threads have all returned */
    st_state state;
    int error;

    st_node *nodes;
    uint32_t count;
    uint32_t capacity;

    st_arena_block *arena;

    st_item *stack;
    size_t stack_count;
    size_t stack_capacity;

    /* files with several names, counted once: the inode and the node of
     * the name that was counted */
    st_link *links;
    size_t links_count;
    size_t links_capacity;

    dev_t dev;          /* the disk being read */
    int open_handles;
    int handle_budget;
    int skip_system;
    uint64_t problems;
    uint32_t current;

    char *root_path;
    size_t root_len;
    DIR *root_dir;
    int root_fd;        /* kept open to find folders closed early again */
};

/* ---- storage ---------------------------------------------------------- */

static const char *arena_copy(st_scan *s, const char *bytes, size_t len)
{
    if (s->arena == NULL || s->arena->used + len > ST_ARENA_BLOCK) {
        st_arena_block *b = malloc(sizeof *b + ST_ARENA_BLOCK);
        if (b == NULL) {
            return NULL;
        }
        b->next = s->arena;
        b->used = 0;
        s->arena = b;
    }
    char *at = s->arena->data + s->arena->used;
    memcpy(at, bytes, len);
    s->arena->used += len;
    return at;
}

static uint32_t node_add(st_scan *s)
{
    if (s->count == s->capacity) {
        uint32_t cap = s->capacity ? s->capacity * 2 : 4096;
        st_node *grown = realloc(s->nodes, (size_t)cap * sizeof *grown);
        if (grown == NULL) {
            return ST_NONE;
        }
        s->nodes = grown;
        s->capacity = cap;
    }
    st_node *n = &s->nodes[s->count];
    memset(n, 0, sizeof *n);
    n->parent = n->first_child = n->next_sibling = n->link_next = ST_NONE;
    return s->count++;
}

static int push(st_scan *s, st_item item)
{
    if (s->stack_count == s->stack_capacity) {
        size_t cap = s->stack_capacity ? s->stack_capacity * 2 : 1024;
        st_item *grown = realloc(s->stack, cap * sizeof *grown);
        if (grown == NULL) {
            return -1;
        }
        s->stack = grown;
        s->stack_capacity = cap;
    }
    s->stack[s->stack_count++] = item;
    return 0;
}

/* Hash map from inode to the first name found of a file with several
 * names; open addressing.  Returns that node, or ST_NONE when "node" is
 * the first name (it is then recorded). */
static uint32_t link_first_name(st_scan *s, ino_t ino, uint32_t node)
{
    if (s->links_count * 2 >= s->links_capacity) {
        size_t cap = s->links_capacity ? s->links_capacity * 2 : 1024;
        st_link *grown = calloc(cap, sizeof *grown);
        if (grown == NULL) {
            return ST_NONE;
        }
        size_t i;
        for (i = 0; i < s->links_capacity; i++) {
            ino_t v = s->links[i].ino;
            if (v != 0) {
                size_t h = (size_t)(v * 11400714819323198485ull) & (cap - 1);
                while (grown[h].ino != 0) {
                    h = (h + 1) & (cap - 1);
                }
                grown[h] = s->links[i];
            }
        }
        free(s->links);
        s->links = grown;
        s->links_capacity = cap;
    }
    /* inode 0 never names a file, so it marks a free slot */
    ino_t key = ino ? ino : (ino_t)-1;
    size_t h = (size_t)(key * 11400714819323198485ull) & (s->links_capacity - 1);
    while (s->links[h].ino != 0) {
        if (s->links[h].ino == key) {
            return s->links[h].node;
        }
        h = (h + 1) & (s->links_capacity - 1);
    }
    s->links[h].ino = key;
    s->links[h].node = node;
    s->links_count++;
    return ST_NONE;
}

/* ---- handles ---------------------------------------------------------- */

static void handle_release(st_scan *s, st_handle *h)
{
    while (h != NULL) {
        if (--h->refs > 0) {
            return;
        }
        st_handle *parent = h->parent;
        if (h->dir != NULL) {
            closedir(h->dir);
            s->open_handles--;
        }
        free(h);
        h = parent;
    }
}

/* One subfolder of h has been opened (or given up on). */
static void handle_done_waiting(st_scan *s, st_handle *h)
{
    if (h == NULL) {
        return;
    }
    if (--h->waiting == 0 && h->dir != NULL) {
        closedir(h->dir);
        h->dir = NULL;
        s->open_handles--;
    }
    handle_release(s, h);
}

static int open_checked(int parentfd, const char *name, size_t len, dev_t dev, ino_t ino)
{
    char buf[1024];
    if (len >= sizeof buf) {
        errno = ENAMETOOLONG;
        return -1;
    }
    memcpy(buf, name, len);
    buf[len] = '\0';
    int fd = openat(parentfd, buf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) {
        return -1;
    }
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISDIR(st.st_mode) || st.st_dev != dev || st.st_ino != ino) {
        /* replaced by something else since it was listed */
        close(fd);
        errno = ESTALE;
        return -1;
    }
    return fd;
}

/* A descriptor of h's folder for openat: its own, or, when it was closed
 * early, a fresh one opened from its nearest open ancestor (or the root),
 * checking each step; *temporary then says the caller must close it. */
static int handle_fd(st_scan *s, st_handle *h, int *temporary)
{
    *temporary = 0;
    if (h->dir != NULL) {
        return dirfd(h->dir);
    }
    size_t depth = 0, cap = 64;
    st_handle **chain = malloc(cap * sizeof *chain);
    if (chain == NULL) {
        return -1;
    }
    st_handle *a = h;
    while (a != NULL && a->dir == NULL && a->parent != NULL) {
        if (depth == cap) {
            st_handle **grown = realloc(chain, cap * 2 * sizeof *grown);
            if (grown == NULL) {
                free(chain);
                return -1;
            }
            chain = grown;
            cap *= 2;
        }
        chain[depth++] = a;
        a = a->parent;
    }
    /* a is open, or it is the root's handle, which root_fd stands for */
    int fd = (a != NULL && a->dir != NULL) ? dirfd(a->dir) : s->root_fd;
    int own = 0;
    size_t i = depth;
    while (i > 0 && fd >= 0) {
        i--;
        int next = open_checked(fd, chain[i]->name, chain[i]->name_len, chain[i]->dev, chain[i]->ino);
        if (own) {
            close(fd);
        }
        fd = next;
        own = 1;
    }
    free(chain);
    if (fd < 0) {
        return -1;
    }
    *temporary = own;
    return fd;
}

/* ---- reading one folder ----------------------------------------------- */

typedef struct st_entry {
    size_t name_off;
    uint16_t name_len;
    uint8_t type;
    uint8_t exec;
    uint32_t nlink;
    dev_t dev;
    ino_t ino;
    uint64_t alloc;
    uint64_t apparent;
    int64_t mtime;
} st_entry;

typedef struct st_buffer {
    st_entry *entries;
    size_t count, capacity;
    char *names;
    size_t names_used, names_capacity;
} st_buffer;

static int is_system_folder(const char *name)
{
    static const char *const skipped[] = { "proc", "sys", "dev", "run", NULL };
    int i;
    for (i = 0; skipped[i]; i++) {
        if (strcmp(name, skipped[i]) == 0) {
            return 1;
        }
    }
    return 0;
}

/* Reads the entries of an open folder into buf; returns 0, or -1 when
 * memory ran out.  Entries that vanish or cannot be looked at are left
 * out and counted as problems. */
static int read_folder(st_scan *s, DIR *dir, int at_root, st_buffer *buf, uint64_t *problems)
{
    int fd = dirfd(dir);
    struct dirent *de;
    buf->count = 0;
    buf->names_used = 0;
    for (;;) {
        if (s->cancel) {
            return 0;
        }
        errno = 0;
        de = readdir(dir);
        if (de == NULL) {
            if (errno != 0) {
                (*problems)++;
            }
            break;
        }
        const char *name = de->d_name;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'))) {
            continue;
        }
        if (at_root && s->skip_system && is_system_folder(name)) {
            continue;
        }
        struct stat st;
        if (fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) != 0) {
            if (errno != ENOENT) {
                (*problems)++;
            }
            continue;
        }
        if (st.st_dev != s->dev) {
            /* another disk mounted here: not part of this one */
            continue;
        }
        size_t len = strlen(name);
        if (len > 0xFFFF) {
            (*problems)++;
            continue;
        }
        if (buf->count == buf->capacity) {
            size_t cap = buf->capacity ? buf->capacity * 2 : 256;
            st_entry *grown = realloc(buf->entries, cap * sizeof *grown);
            if (grown == NULL) {
                return -1;
            }
            buf->entries = grown;
            buf->capacity = cap;
        }
        if (buf->names_used + len > buf->names_capacity) {
            size_t cap = buf->names_capacity ? buf->names_capacity * 2 : 16384;
            while (cap < buf->names_used + len) {
                cap *= 2;
            }
            char *grown = realloc(buf->names, cap);
            if (grown == NULL) {
                return -1;
            }
            buf->names = grown;
            buf->names_capacity = cap;
        }
        st_entry *e = &buf->entries[buf->count++];
        e->name_off = buf->names_used;
        e->name_len = (uint16_t)len;
        memcpy(buf->names + buf->names_used, name, len);
        buf->names_used += len;
        if (S_ISDIR(st.st_mode)) {
            e->type = ST_TYPE_DIR;
        } else if (S_ISLNK(st.st_mode)) {
            e->type = ST_TYPE_LINK;
        } else if (S_ISREG(st.st_mode)) {
            e->type = ST_TYPE_FILE;
        } else {
            e->type = ST_TYPE_OTHER;
        }
        e->exec = S_ISREG(st.st_mode) && (st.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0;
        e->nlink = (uint32_t)st.st_nlink;
        e->dev = st.st_dev;
        e->ino = st.st_ino;
        e->alloc = (uint64_t)st.st_blocks * 512u;
        /* A folder's length is bookkeeping, not content; du leaves it
         * out of the apparent size as well. */
        e->apparent = S_ISDIR(st.st_mode) ? 0 : (uint64_t)st.st_size;
        e->mtime = (int64_t)st.st_mtime;
    }
    return 0;
}

/* Adds the entries read for folder "parent" to the tree and queues the
 * subfolders.  Called with the lock held. */
static int append_folder(st_scan *s, uint32_t parent, st_buffer *buf, DIR *dir,
                         st_handle *parent_handle, const char *own_name, uint16_t own_len,
                         dev_t own_dev, ino_t own_ino)
{
    uint64_t alloc = 0, apparent = 0;
    uint32_t folders = 0;
    size_t i;
    /* new subfolder nodes are contiguous from here */
    uint32_t first_new = s->count;
    for (i = 0; i < buf->count; i++) {
        st_entry *e = &buf->entries[i];
        uint32_t idx = node_add(s);
        if (idx == ST_NONE) {
            return -1;
        }
        st_node *n = &s->nodes[idx];
        n->name = arena_copy(s, buf->names + e->name_off, e->name_len);
        if (n->name == NULL) {
            return -1;
        }
        n->name_len = e->name_len;
        n->type = e->type;
        n->mtime = e->mtime;
        n->parent = parent;
        n->alloc = e->alloc;
        n->apparent = e->apparent;
        if (e->exec) {
            n->flags |= ST_FLAG_EXEC;
        }
        if (e->type != ST_TYPE_DIR && e->nlink > 1) {
            uint32_t first = link_first_name(s, e->ino, idx);
            if (first != ST_NONE) {
                /* counted at its first name; joins that name's ring */
                st_node *f = &s->nodes[first];
                n->alloc = 0;
                n->apparent = 0;
                n->flags |= ST_FLAG_LINK_SEEN;
                n->link_next = f->link_next == ST_NONE ? first : f->link_next;
                f->link_next = idx;
            }
        }
        if (e->type == ST_TYPE_DIR) {
            folders++;
        } else {
            n->flags |= ST_FLAG_DONE;
        }
        n->next_sibling = s->nodes[parent].first_child;
        s->nodes[parent].first_child = idx;
        alloc += n->alloc;
        apparent += n->apparent;
    }

    /* every folder above gains the sizes and items */
    uint32_t a = parent;
    while (a != ST_NONE) {
        st_node *n = &s->nodes[a];
        n->alloc += alloc;
        n->apparent += apparent;
        n->items += (uint32_t)buf->count;
        a = n->parent;
    }
    s->nodes[parent].flags |= folders == 0 ? ST_FLAG_DONE : 0;

    if (folders == 0) {
        return 1; /* the caller closes the folder */
    }

    st_handle *h = calloc(1, sizeof *h);
    if (h == NULL) {
        return -1;
    }
    h->parent = parent_handle;
    if (parent_handle != NULL) {
        parent_handle->refs++;
    }
    h->name = own_name;
    h->name_len = own_len;
    h->dev = own_dev;
    h->ino = own_ino;
    h->waiting = folders;
    h->refs = folders;
    if (s->open_handles < s->handle_budget) {
        h->dir = dir;
        s->open_handles++;
    } else {
        /* too many open: close now, open again from the parent later */
        closedir(dir);
    }

    for (i = 0; i < buf->count; i++) {
        st_entry *e = &buf->entries[i];
        if (e->type != ST_TYPE_DIR) {
            continue;
        }
        uint32_t idx = first_new + (uint32_t)i;
        st_item item = { h, idx, s->nodes[idx].name, e->name_len, e->dev, e->ino };
        if (push(s, item) != 0) {
            return -1;
        }
    }
    pthread_cond_broadcast(&s->wake);
    return 0;
}

static void *worker(void *arg)
{
    st_scan *s = arg;
    st_buffer buf;
    memset(&buf, 0, sizeof buf);

    pthread_mutex_lock(&s->lock);
    for (;;) {
        while (s->stack_count == 0 && s->busy > 0 && !s->cancel) {
            pthread_cond_wait(&s->wake, &s->lock);
        }
        if (s->cancel || s->stack_count == 0) {
            break;
        }
        st_item item = s->stack[--s->stack_count];
        s->busy++;
        s->current = item.node;

        DIR *dir = NULL;
        int fd = -1;
        /* this folder's handle will hang below its parent's */
        st_handle *ph = item.parent;
        if (ph != NULL) {
            ph->refs++;
        }
        if (item.parent == NULL) {
            dir = s->root_dir;
            s->root_dir = NULL;
        } else {
            int temporary = 0;
            int pfd = handle_fd(s, item.parent, &temporary);
            if (pfd >= 0) {
                /* The parent stays open while this item holds a ref. */
                pthread_mutex_unlock(&s->lock);
                fd = open_checked(pfd, item.name, item.name_len, item.dev, item.ino);
                if (fd < 0 && (errno == EMFILE || errno == ENFILE)) {
                    /* out of descriptors for a moment: try once more */
                    usleep(1000);
                    fd = open_checked(pfd, item.name, item.name_len, item.dev, item.ino);
                }
                if (temporary) {
                    close(pfd);
                }
                pthread_mutex_lock(&s->lock);
            }
            handle_done_waiting(s, item.parent);
            item.parent = NULL;
            if (fd >= 0) {
                dir = fdopendir(fd);
                if (dir == NULL) {
                    close(fd);
                }
            }
        }
        if (dir == NULL) {
            s->nodes[item.node].flags |= ST_FLAG_UNREADABLE | ST_FLAG_DONE;
            s->problems++;
            handle_release(s, ph);
            s->busy--;
            pthread_cond_broadcast(&s->wake);
            continue;
        }
        pthread_mutex_unlock(&s->lock);

        uint64_t problems = 0;
        int failed = read_folder(s, dir, item.node == 0, &buf, &problems);

        pthread_mutex_lock(&s->lock);
        s->problems += problems;
        int kept = 0;
        if (failed == 0 && !s->cancel) {
            /* the handle's own name, for opening it again, is the node's */
            int r = append_folder(s, item.node, &buf, dir, ph, s->nodes[item.node].name,
                                  s->nodes[item.node].name_len, item.dev, item.ino);
            if (r < 0) {
                s->cancel = 1;
                s->error = ENOMEM;
            }
            kept = r == 0;
        }
        if (!kept) {
            closedir(dir);
        }
        handle_release(s, ph);
        s->busy--;
        pthread_cond_broadcast(&s->wake);
    }
    pthread_cond_broadcast(&s->wake);
    pthread_mutex_unlock(&s->lock);
    free(buf.entries);
    free(buf.names);
    return NULL;
}

/* ---- public ----------------------------------------------------------- */

st_scan *st_scan_start(const char *path, const st_scan_options *options)
{
    st_scan *s = calloc(1, sizeof *s);
    if (s == NULL) {
        return NULL;
    }
    pthread_mutex_init(&s->lock, NULL);
    pthread_cond_init(&s->wake, NULL);
    s->root_len = strlen(path);
    while (s->root_len > 1 && path[s->root_len - 1] == '/') {
        s->root_len--;
    }
    s->root_path = malloc(s->root_len + 1);
    if (s->root_path == NULL) {
        free(s);
        return NULL;
    }
    memcpy(s->root_path, path, s->root_len);
    s->root_path[s->root_len] = '\0';

    uint32_t root = node_add(s);
    if (root == ST_NONE) {
        free(s->root_path);
        free(s);
        return NULL;
    }
    s->nodes[0].name = s->root_path;
    s->nodes[0].name_len = (uint16_t)(s->root_len > 0xFFFF ? 0xFFFF : s->root_len);
    s->nodes[0].type = ST_TYPE_DIR;
    s->finished = 1;
    s->root_fd = -1;

    int fd = open(s->root_path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NONBLOCK);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) != 0 || !S_ISDIR(st.st_mode)) {
        s->error = fd < 0 ? errno : ENOTDIR;
        if (fd >= 0) {
            close(fd);
        }
        s->state = ST_STATE_FAILED;
        s->nodes[0].flags |= ST_FLAG_UNREADABLE | ST_FLAG_DONE;
        return s;
    }
    s->root_fd = dup(fd);
    s->root_dir = fdopendir(fd);
    if (s->root_dir == NULL) {
        s->error = errno;
        close(fd);
        s->state = ST_STATE_FAILED;
        return s;
    }
    s->dev = st.st_dev;
    s->nodes[0].alloc = (uint64_t)st.st_blocks * 512u;
    s->nodes[0].mtime = (int64_t)st.st_mtime;
    s->skip_system = options ? options->skip_system : 1;
    if (!(s->root_len == 1 && s->root_path[0] == '/')) {
        s->skip_system = 0;
    }

    /* As many descriptors as the system allows, then a share of them. */
    struct rlimit rl;
    if (getrlimit(RLIMIT_NOFILE, &rl) == 0) {
        if (rl.rlim_cur < rl.rlim_max && rl.rlim_cur < 65536) {
            rlim_t want = rl.rlim_max < 65536 ? rl.rlim_max : 65536;
            rl.rlim_cur = want;
            setrlimit(RLIMIT_NOFILE, &rl);
            getrlimit(RLIMIT_NOFILE, &rl);
        }
        long cur = rl.rlim_cur == RLIM_INFINITY ? 65536 : (long)rl.rlim_cur;
        s->handle_budget = (int)(cur / 4 > 4096 ? 4096 : cur / 4);
    }
    if (s->handle_budget < 16) {
        s->handle_budget = 16;
    }

    st_item item = { NULL, 0, NULL, 0, st.st_dev, st.st_ino };
    push(s, item);

    int threads = options && options->threads > 0 ? options->threads : 0;
    if (threads == 0) {
        long cpus = sysconf(_SC_NPROCESSORS_ONLN);
        /* reading waits on the disk, so a few more threads than cores */
        threads = cpus > 0 ? (int)cpus * 2 : 4;
        if (threads < 4) {
            threads = 4;
        }
    }
    if (threads > ST_MAX_THREADS) {
        threads = ST_MAX_THREADS;
    }
    s->state = ST_STATE_RUNNING;
    s->finished = 0;
    int i;
    for (i = 0; i < threads; i++) {
        if (pthread_create(&s->threads[s->thread_count], NULL, worker, s) == 0) {
            s->thread_count++;
        }
    }
    if (s->thread_count == 0) {
        /* no threads at all: read on this one */
        worker(s);
    }
    return s;
}

void st_scan_cancel(st_scan *s)
{
    pthread_mutex_lock(&s->lock);
    s->cancel = 1;
    pthread_cond_broadcast(&s->wake);
    pthread_mutex_unlock(&s->lock);
}

void st_scan_wait(st_scan *s)
{
    pthread_mutex_lock(&s->lock);
    if (s->finished) {
        pthread_mutex_unlock(&s->lock);
        return;
    }
    s->finished = 1;
    pthread_mutex_unlock(&s->lock);
    int i;
    for (i = 0; i < s->thread_count; i++) {
        pthread_join(s->threads[i], NULL);
    }
    pthread_mutex_lock(&s->lock);
    /* close what a cancelled scan left waiting */
    while (s->stack_count > 0) {
        st_item item = s->stack[--s->stack_count];
        if (item.parent != NULL) {
            handle_done_waiting(s, item.parent);
        }
    }
    if (s->root_dir != NULL) {
        closedir(s->root_dir);
        s->root_dir = NULL;
    }
    if (s->state == ST_STATE_RUNNING) {
        s->state = s->cancel ? ST_STATE_CANCELLED : ST_STATE_DONE;
    }
    pthread_mutex_unlock(&s->lock);
}

st_state st_scan_state(st_scan *s)
{
    pthread_mutex_lock(&s->lock);
    st_state state = s->state;
    int idle = state == ST_STATE_RUNNING && (s->cancel || (s->stack_count == 0 && s->busy == 0));
    pthread_mutex_unlock(&s->lock);
    if (idle) {
        /* the threads are leaving; collect them for a final state */
        st_scan_wait(s);
        pthread_mutex_lock(&s->lock);
        state = s->state;
        pthread_mutex_unlock(&s->lock);
    }
    return state;
}

int st_scan_error(st_scan *s)
{
    return s->error;
}

void st_scan_free(st_scan *s)
{
    if (s == NULL) {
        return;
    }
    st_scan_cancel(s);
    st_scan_wait(s);
    while (s->arena) {
        st_arena_block *next = s->arena->next;
        free(s->arena);
        s->arena = next;
    }
    free(s->nodes);
    free(s->stack);
    free(s->links);
    free(s->root_path);
    if (s->root_fd >= 0) {
        close(s->root_fd);
    }
    pthread_mutex_destroy(&s->lock);
    pthread_cond_destroy(&s->wake);
    free(s);
}

void st_scan_lock(st_scan *s)
{
    pthread_mutex_lock(&s->lock);
}

void st_scan_unlock(st_scan *s)
{
    pthread_mutex_unlock(&s->lock);
}

uint32_t st_scan_count(st_scan *s)
{
    return s->count;
}

st_node *st_scan_node(st_scan *s, uint32_t index)
{
    return index < s->count ? &s->nodes[index] : NULL;
}

uint64_t st_scan_problems(st_scan *s)
{
    return s->problems;
}

uint32_t st_scan_current(st_scan *s)
{
    return s->current;
}

size_t st_scan_path(st_scan *s, uint32_t index, char *buf, size_t size)
{
    /* length first, then fill from the end */
    size_t need = 0;
    uint32_t a;
    for (a = index; a != ST_NONE && a != 0; a = s->nodes[a].parent) {
        need += 1 + s->nodes[a].name_len;
    }
    need += s->root_len;
    if (s->root_len == 1 && s->root_path[0] == '/' && index != 0) {
        need -= 1; /* "/" + "/usr" is "/usr" */
    }
    if (size == 0) {
        return need;
    }
    if (need + 1 > size) {
        size_t n = s->root_len < size - 1 ? s->root_len : size - 1;
        memcpy(buf, s->root_path, n);
        buf[n] = '\0';
        return need;
    }
    size_t end = need;
    buf[end] = '\0';
    for (a = index; a != ST_NONE && a != 0; a = s->nodes[a].parent) {
        st_node *n = &s->nodes[a];
        end -= n->name_len;
        memcpy(buf + end, n->name, n->name_len);
        end -= 1;
        buf[end] = '/';
    }
    if (!(s->root_len == 1 && s->root_path[0] == '/' && index != 0)) {
        memcpy(buf, s->root_path, s->root_len);
    }
    return need;
}

static int is_digit(unsigned char c)
{
    return c >= '0' && c <= '9';
}

static unsigned char fold(unsigned char c)
{
    return (c >= 'A' && c <= 'Z') ? (unsigned char)(c - 'A' + 'a') : c;
}

/* Names in the order people count in: numbers by their value (song2
 * before song10), letters regardless of case; the raw bytes decide only
 * between names that are otherwise the same, so the order is stable. */
static int name_cmp(const st_node *x, const st_node *y)
{
    const unsigned char *a = (const unsigned char *)x->name, *b = (const unsigned char *)y->name;
    size_t i = 0, j = 0, na = x->name_len, nb = y->name_len;
    while (i < na && j < nb) {
        if (is_digit(a[i]) && is_digit(b[j])) {
            while (i < na && a[i] == '0') {
                i++;
            }
            while (j < nb && b[j] == '0') {
                j++;
            }
            size_t si = i, sj = j;
            while (i < na && is_digit(a[i])) {
                i++;
            }
            while (j < nb && is_digit(b[j])) {
                j++;
            }
            if (i - si != j - sj) {
                return i - si < j - sj ? -1 : 1;
            }
            int c = memcmp(a + si, b + sj, i - si);
            if (c != 0) {
                return c;
            }
            continue;
        }
        if (fold(a[i]) != fold(b[j])) {
            return fold(a[i]) < fold(b[j]) ? -1 : 1;
        }
        i++;
        j++;
    }
    if (i < na || j < nb) {
        return i < na ? 1 : -1;
    }
    size_t n = na < nb ? na : nb;
    int c = memcmp(a, b, n);
    if (c != 0) {
        return c;
    }
    return (int)na - (int)nb;
}

static int by_size(const void *a, const void *b, void *ctx)
{
    st_scan *s = ctx;
    const st_node *x = &s->nodes[*(const uint32_t *)a];
    const st_node *y = &s->nodes[*(const uint32_t *)b];
    if (x->alloc != y->alloc) {
        return x->alloc > y->alloc ? -1 : 1;
    }
    return name_cmp(x, y);
}

/* A plain merge sort with a context, since qsort_r differs per system. */
static void sort_indexes(st_scan *s, uint32_t *v, uint32_t n)
{
    if (n < 2) {
        return;
    }
    uint32_t *tmp = malloc((size_t)n * sizeof *tmp);
    if (tmp == NULL) {
        /* insertion sort needs no memory */
        uint32_t i, j;
        for (i = 1; i < n; i++) {
            uint32_t x = v[i];
            for (j = i; j > 0 && by_size(&v[j - 1], &x, s) > 0; j--) {
                v[j] = v[j - 1];
            }
            v[j] = x;
        }
        return;
    }
    uint32_t width, i;
    uint32_t *src = v, *dst = tmp;
    for (width = 1; width < n; width *= 2) {
        for (i = 0; i < n; i += 2 * width) {
            uint32_t lo = i, mid = i + width < n ? i + width : n, hi = i + 2 * width < n ? i + 2 * width : n;
            uint32_t l = lo, r = mid, k = lo;
            while (l < mid && r < hi) {
                dst[k++] = by_size(&src[r], &src[l], s) < 0 ? src[r++] : src[l++];
            }
            while (l < mid) {
                dst[k++] = src[l++];
            }
            while (r < hi) {
                dst[k++] = src[r++];
            }
        }
        uint32_t *t = src;
        src = dst;
        dst = t;
    }
    if (src != v) {
        memcpy(v, src, (size_t)n * sizeof *v);
    }
    free(tmp);
}

uint32_t st_scan_children(st_scan *s, uint32_t index, uint32_t *out, uint32_t max)
{
    if (index >= s->count) {
        return 0;
    }
    uint32_t n = 0, c;
    for (c = s->nodes[index].first_child; c != ST_NONE; c = s->nodes[c].next_sibling) {
        n++;
    }
    if (max == 0) {
        return n;
    }
    uint32_t *all = malloc((size_t)(n ? n : 1) * sizeof *all);
    if (all == NULL) {
        return 0;
    }
    uint32_t i = 0;
    for (c = s->nodes[index].first_child; c != ST_NONE; c = s->nodes[c].next_sibling) {
        all[i++] = c;
    }
    sort_indexes(s, all, n);
    if (max > 0 && out != NULL) {
        memcpy(out, all, (size_t)(n < max ? n : max) * sizeof *out);
    }
    free(all);
    return n;
}

/* Another name of file "f", in the tree and not below "gone", or ST_NONE. */
static uint32_t name_outside(st_scan *s, uint32_t f, uint32_t gone)
{
    uint32_t m;
    for (m = s->nodes[f].link_next; m != ST_NONE && m != f; m = s->nodes[m].link_next) {
        if (!st_scan_is_below(s, m, gone)) {
            return m;
        }
    }
    return ST_NONE;
}

/* Calls "visit" for each file below and including "index" that has
 * other names in the tree. */
static void each_linked_file(st_scan *s, uint32_t index, void (*visit)(st_scan *, uint32_t, uint32_t, void *),
                             void *context)
{
    if (s->links_count == 0) {
        return;
    }
    size_t cap = 64, top = 0;
    uint32_t *stack = malloc(cap * sizeof *stack);
    if (stack == NULL) {
        return;
    }
    stack[top++] = index;
    while (top > 0) {
        uint32_t i = stack[--top];
        st_node *n = &s->nodes[i];
        if (n->link_next != ST_NONE) {
            visit(s, i, index, context);
        }
        uint32_t c;
        for (c = n->first_child; c != ST_NONE; c = s->nodes[c].next_sibling) {
            if (top == cap) {
                uint32_t *grown = realloc(stack, cap * 2 * sizeof *grown);
                if (grown == NULL) {
                    free(stack);
                    return;
                }
                stack = grown;
                cap *= 2;
            }
            stack[top++] = c;
        }
    }
    free(stack);
}

static void count_kept(st_scan *s, uint32_t f, uint32_t gone, void *context)
{
    if (!(s->nodes[f].flags & ST_FLAG_LINK_SEEN) && name_outside(s, f, gone) != ST_NONE) {
        *(uint64_t *)context += s->nodes[f].alloc;
    }
}

uint64_t st_scan_removal_frees(st_scan *s, uint32_t index)
{
    if (index >= s->count) {
        return 0;
    }
    uint64_t kept = 0;
    each_linked_file(s, index, count_kept, &kept);
    uint64_t alloc = s->nodes[index].alloc;
    return kept < alloc ? alloc - kept : 0;
}

/* A name of a file goes: when it carried the file's size and another
 * name stays, that name carries it from now on; and it leaves the ring. */
static void hand_over(st_scan *s, uint32_t f, uint32_t gone, void *context)
{
    (void)context;
    st_node *n = &s->nodes[f];
    uint32_t heir = name_outside(s, f, gone);
    if (heir != ST_NONE && !(n->flags & ST_FLAG_LINK_SEEN)) {
        st_node *h = &s->nodes[heir];
        h->alloc = n->alloc;
        h->apparent = n->apparent;
        h->flags &= (uint8_t)~ST_FLAG_LINK_SEEN;
        uint32_t a;
        for (a = h->parent; a != ST_NONE; a = s->nodes[a].parent) {
            s->nodes[a].alloc += n->alloc;
            s->nodes[a].apparent += n->apparent;
        }
    }
    uint32_t prev = f;
    while (s->nodes[prev].link_next != f) {
        prev = s->nodes[prev].link_next;
    }
    /* when only one name is left, it is a file of one name again */
    s->nodes[prev].link_next = n->link_next == prev ? ST_NONE : n->link_next;
    n->link_next = ST_NONE;
}

int st_scan_remove(st_scan *s, uint32_t index)
{
    if (index == 0 || index >= s->count || (s->nodes[index].flags & ST_FLAG_REMOVED)) {
        return -1;
    }
    /* first move the sizes of files that keep a name elsewhere, so that
     * taking the node's size off below leaves them counted once */
    each_linked_file(s, index, hand_over, NULL);
    st_node *n = &s->nodes[index];
    uint32_t parent = n->parent;
    /* unlink from the parent's list */
    uint32_t *link = &s->nodes[parent].first_child;
    while (*link != ST_NONE && *link != index) {
        link = &s->nodes[*link].next_sibling;
    }
    if (*link == index) {
        *link = n->next_sibling;
    }
    n->next_sibling = ST_NONE;
    uint32_t items = n->items + 1;
    uint32_t a;
    for (a = parent; a != ST_NONE; a = s->nodes[a].parent) {
        st_node *p = &s->nodes[a];
        p->alloc -= n->alloc <= p->alloc ? n->alloc : p->alloc;
        p->apparent -= n->apparent <= p->apparent ? n->apparent : p->apparent;
        p->items -= items <= p->items ? items : p->items;
    }
    n->flags |= ST_FLAG_REMOVED;
    return 0;
}

void st_scan_mark_trash(st_scan *s, uint32_t index)
{
    if (index < s->count) {
        s->nodes[index].flags |= ST_FLAG_TRASH;
    }
}

int st_scan_is_below(st_scan *s, uint32_t index, uint32_t ancestor)
{
    uint32_t a;
    for (a = index; a != ST_NONE && a < s->count; a = s->nodes[a].parent) {
        if (a == ancestor) {
            return 1;
        }
    }
    return 0;
}

uint32_t st_scan_largest_files(st_scan *s, uint32_t index, uint32_t *out, uint32_t max)
{
    if (max == 0 || index >= s->count) {
        return 0;
    }
    /* walk the subtree with an explicit stack; keep a small sorted list */
    uint32_t have = 0;
    size_t cap = 256, top = 0;
    uint32_t *stack = malloc(cap * sizeof *stack);
    if (stack == NULL) {
        return 0;
    }
    stack[top++] = index;
    while (top > 0) {
        uint32_t i = stack[--top];
        st_node *n = &s->nodes[i];
        /* what is in the Trash is not offered again */
        if (n->flags & ST_FLAG_TRASH) {
            continue;
        }
        if (n->type == ST_TYPE_DIR) {
            uint32_t c;
            for (c = n->first_child; c != ST_NONE; c = s->nodes[c].next_sibling) {
                if (top == cap) {
                    uint32_t *grown = realloc(stack, cap * 2 * sizeof *grown);
                    if (grown == NULL) {
                        free(stack);
                        return have;
                    }
                    stack = grown;
                    cap *= 2;
                }
                stack[top++] = c;
            }
            continue;
        }
        if (n->type != ST_TYPE_FILE || n->alloc == 0) {
            continue;
        }
        if (have == max && by_size(&out[have - 1], &i, s) <= 0) {
            continue;
        }
        uint32_t pos = have < max ? have++ : max - 1;
        while (pos > 0 && by_size(&out[pos - 1], &i, s) > 0) {
            out[pos] = out[pos - 1];
            pos--;
        }
        out[pos] = i;
    }
    free(stack);
    return have;
}
