/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef OV_EHRANGES_H
#define OV_EHRANGES_H

#include <stdint.h>
#include <stddef.h>

/*
 * Where the functions of an x86_64 ELF object are, from its unwind tables
 * (.eh_frame_hdr and .eh_frame): every function the compiler or assembler gave
 * unwind information has a range [start, end), and what lies outside all of
 * them is padding or data kept in the code segment (a precomputed table, such as
 * OpenSSL's P-256 points). The syscall scanner uses the ranges to tell a real
 * "0f 05" from two bytes of such a table or of another instruction.
 */
typedef struct {
	uint64_t start, end;   /* virtual addresses, before any load bias */
} eh_rng_t;

typedef struct {
	eh_rng_t *rng;         /* sorted by start */
	size_t n;
	/* the object's loadable segments, to turn a file offset into an address */
	uint64_t seg_off[8], seg_vaddr[8], seg_filesz[8];
	int nseg;
} eh_hint_t;

/* hint for scanning: ranges, and the virtual address of the first code byte */
typedef struct scan_hint {
	const eh_rng_t *rng;
	size_t n;
	uint64_t vbase;
} scan_hint_t;

typedef long (*eh_read_fn)(void *ctx, void *buf, size_t len, uint64_t off);
typedef void *(*eh_alloc_fn)(size_t len);
typedef void (*eh_free_fn)(void *p, size_t len);

/* build the ranges of the object read through rd (a file, member offsets);
 * returns 0 and fills h (h->rng from alloc, size *cap), or -1: no unwind
 * tables or a form not understood, so the caller keeps to its heuristics */
int eh_hint_load(eh_read_fn rd, void *ctx, eh_alloc_fn al, eh_free_fn fr,
	eh_hint_t *h, size_t *cap);

/* the same from an object already in memory: its program headers at phdr */
int eh_hint_mem(const unsigned char *phdr, size_t phnum, size_t phentsize,
	uint64_t bias, eh_alloc_fn al, eh_free_fn fr, eh_hint_t *h, size_t *cap);

/* whether the ranges are good for telling code from data in the len bytes at
 * address vbase */
int eh_hint_describes(const eh_hint_t *h, uint64_t vbase, size_t len);

void eh_hint_free(eh_hint_t *h, size_t cap, eh_free_fn fr);

/* the virtual address of file offset off, or ~0 when no segment holds it */
uint64_t eh_vaddr_of(const eh_hint_t *h, uint64_t off);

#endif
