/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LF_LOADER_H
#define LF_LOADER_H

#include <stdint.h>
#include <stddef.h>

#define LF_MAX_SEG 16

#define LF_PROT_READ  0x1
#define LF_PROT_WRITE 0x2
#define LF_PROT_EXEC  0x4

/* one mmap request derived from a PT_LOAD program header */
typedef struct {
	uint64_t map_addr;   /* page-aligned virtual address to map at (pre-bias) */
	uint64_t map_off;    /* page-aligned file offset of the first byte to copy */
	uint64_t copy_len;   /* exact bytes to copy from the file into the mapping */
	uint64_t file_len;   /* page-aligned extent of the file-backed portion */
	uint64_t mem_len;    /* page-aligned total extent incl. bss (>= file_len) */
	int prot;
} loader_seg_t;

typedef struct {
	loader_seg_t seg[LF_MAX_SEG];
	int nseg;
	uint64_t entry;       /* e_entry (pre-bias) */
	uint64_t phoff;       /* program header table file offset */
	uint16_t phentsize;
	uint16_t phnum;
	uint64_t phdr_vaddr;  /* vaddr where the phdrs are loaded, 0 if not in a LOAD */
	int is_pie;           /* ET_DYN */
	uint64_t interp_off;  /* file offset of PT_INTERP string, 0 if none */
	uint64_t interp_len;
	uint64_t min_vaddr;   /* lowest page-aligned LOAD vaddr */
} loader_plan_t;

/* Parse program headers into a mmap plan. page_size must be a power of two.
 * Returns 0 on success, -1 on malformed input. Pure: touches only elf[0..len). */
int loader_plan(const unsigned char *elf, size_t len, uint64_t page_size,
	loader_plan_t *out);

#endif
