/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the parts of the loader share. It runs without a C library. */
#ifndef LF_SYSTEM_H
#define LF_SYSTEM_H

#include <stddef.h>
#include <stdint.h>

#if defined(__aarch64__)
#include "aarch64/numbers.h"
#include "aarch64/syscall.h"
#define LF_O_DIRECTORY 040000
#define LF_O_NOFOLLOW 0100000
#define LF_STAT_MODE 16
#define LF_STAT_SIZE 48
#define LF_STAT_MTIME 88
#else
#include "x86_64/numbers.h"
#include "x86_64/syscall.h"
#define LF_O_DIRECTORY 0200000
#define LF_O_NOFOLLOW 0400000
#define LF_STAT_MODE 24
#define LF_STAT_SIZE 48
#define LF_STAT_MTIME 88
#endif

#include "intercept.h"
#include "elf.h"

#define LF_PAGE 4096
#define LF_PATH 4096
#define LF_AT_FDCWD (-100)

#define LF_ENOENT 2
#define LF_EBADF 9
#define LF_ENOMEM 12
#define LF_EACCES 13
#define LF_EFAULT 14
#define LF_EEXIST 17
#define LF_ENOTDIR 20
#define LF_EISDIR 21
#define LF_EINVAL 22
#define LF_EBUSY 16
#define LF_EROFS 30
#define LF_ENAMETOOLONG 36
#define LF_ENOSYS 38
#define LF_ENOTEMPTY 39
#define LF_ELOOP 40

void *memcpy(void *, const void *, size_t);
void *memmove(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);

size_t lf_length(const char *s);
int lf_begins(const char *s, const char *start);
int lf_equal(const char *a, const char *b);

long lf_os_mmap(const void *addr, unsigned long len, int prot, int flags, int fd, uint64_t off);
long lf_os_munmap(void *addr, unsigned long len);
long lf_os_pread(int fd, void *buf, unsigned long n, uint64_t off);
void lf_os_setup_tls(void);
int lf_os_patch_object(uint64_t bias, const loader_plan_t *pl);

static inline int lf_mmap_failed(unsigned long r)
{
	return r > (unsigned long)-4096UL;
}

/* Memory for one use, given back with lf_os_munmap; NULL when there is none. */
void *lf_memory(size_t bytes);

/* LAYERED_FOLDERS_DEBUG=1 tells on standard error what the loader does. */
void lf_dbg_on(int on);
int lf_dbg_enabled(void);
void lf_dbg(const char *s);
void lf_dbgn(const char *s, long v);
void lf_die(const char *message, const char *detail) __attribute__((noreturn));
void lf_warn(const char *message, const char *detail);

/* mapping.c: the hooks that keep code and signals under the loader's control */
void lf_mapping_install(void);
void lf_mapping_add_table(char *file);

/* layers.c */
long lf_fd_path(long fd, char *out);
int lf_layers_have(const char *path);
void lf_layers_read(const char *file);
void lf_layers_install(void);
/* the file the kernel finds behind a name the program uses; 0, or an error */
long lf_layers_find(const char *name, char *out);
void lf_layers_set_program(const char *path);
const char *lf_layers_root(void);

#endif
