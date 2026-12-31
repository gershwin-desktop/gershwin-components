/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the parts of the loader share. It runs without a C library. */
#ifndef OV_SYSTEM_H
#define OV_SYSTEM_H

#include <stddef.h>
#include <stdint.h>

#include "nums.h"
#include "syscall.h"
#include "intercept.h"
#include "elf.h"

#define OV_PAGE 4096
#define OV_PATH 1024
#define OV_PROT_NONE 0

void *memcpy(void *, const void *, size_t);
void *memmove(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);

size_t ov_length(const char *s);

long ov_os_mmap(const void *addr, unsigned long len, int prot, int flags,
	int fd, uint64_t off);
long ov_os_munmap(void *addr, unsigned long len);
unsigned long *ov_os_stack_args(unsigned long *ksp);

static inline int ov_mmap_failed(unsigned long r)
{
	return r > (unsigned long)-4096UL;
}

/* OVERLAY_DEBUG=1 tells on standard error what the loader does. */
void ov_dbg_on(int on);
int ov_dbg_enabled(void);
void ov_dbg(const char *s);
void ov_dbgn(const char *s, long v);
void ov_die(const char *message, const char *detail) __attribute__((noreturn));

/* hooks.c */
/* Patches the code mapped at text from offset off of the file open as fd. */
void ov_patch_code(unsigned char *text, size_t len, int fd, uint64_t off);
/* The program's mmap of code, patched before any of it runs. */
long ov_map_code(const long *a);
struct ov_map;
void ov_hooks_install(const char *self, const struct ov_map *map,
	const char *setting, const char *program);

#endif
