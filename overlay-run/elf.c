/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <elf.h>
#include "elf.h"

/* freestanding: the freestanding runtime defines these; the hosted tests
 * include <string.h> first. The header walks copy the object's own shapes
 * into aligned locals through them (see below). */
void *memcpy(void *, const void *, size_t);

static uint64_t page_down(uint64_t v, uint64_t ps) { return v & ~(ps - 1); }
static uint64_t page_up(uint64_t v, uint64_t ps) { return (v + ps - 1) & ~(ps - 1); }

/*
 * The guest may be either ELF class (a 32-bit program in a 64-bit loader's
 * package, or one the 32-bit loader runs). Whatever the class, the file's own
 * shapes are copied into aligned locals first and normalized into uint64_t,
 * so the class is visible only here and everything downstream sees one shape;
 * the arithmetic afterwards is the same for both. For a 64-bit object this
 * changes no values, only how they are read.
 */
typedef struct {
	uint64_t type;
	uint64_t entry, phoff;
	uint64_t phentsize, phnum;
} ehdr_norm_t;

typedef struct {
	uint64_t p_type, p_flags;
	uint64_t p_offset, p_vaddr, p_filesz, p_memsz;
} phdr_norm_t;

static int ehdr_norm(const unsigned char *elf, int cls, size_t len,
	ehdr_norm_t *out)
{
	if (cls == ELFCLASS32) {
		Elf32_Ehdr eh;

		if (len < sizeof(eh))
			return -1;
		memcpy(&eh, elf, sizeof(eh));
		if (eh.e_phentsize != sizeof(Elf32_Phdr))
			return -1;
		out->type = eh.e_type;
		out->entry = eh.e_entry;
		out->phoff = eh.e_phoff;
		out->phentsize = eh.e_phentsize;
		out->phnum = eh.e_phnum;
		return 0;
	} else if (cls == ELFCLASS64) {
		Elf64_Ehdr eh;

		if (len < sizeof(eh))
			return -1;
		memcpy(&eh, elf, sizeof(eh));
		if (eh.e_phentsize != sizeof(Elf64_Phdr))
			return -1;
		out->type = eh.e_type;
		out->entry = eh.e_entry;
		out->phoff = eh.e_phoff;
		out->phentsize = eh.e_phentsize;
		out->phnum = eh.e_phnum;
		return 0;
	}
	return -1;
}

/* the program header at file offset off, in the object's own class */
static void phdr_norm(const unsigned char *elf, uint64_t off, int cls,
	phdr_norm_t *out)
{
	if (cls == ELFCLASS32) {
		Elf32_Phdr ph;

		memcpy(&ph, elf + off, sizeof(ph));
		out->p_type = ph.p_type;
		out->p_flags = ph.p_flags;
		out->p_offset = ph.p_offset;
		out->p_vaddr = ph.p_vaddr;
		out->p_filesz = ph.p_filesz;
		out->p_memsz = ph.p_memsz;
	} else {
		Elf64_Phdr ph;

		memcpy(&ph, elf + off, sizeof(ph));
		out->p_type = ph.p_type;
		out->p_flags = ph.p_flags;
		out->p_offset = ph.p_offset;
		out->p_vaddr = ph.p_vaddr;
		out->p_filesz = ph.p_filesz;
		out->p_memsz = ph.p_memsz;
	}
}

int loader_plan(const unsigned char *elf, size_t len, uint64_t page_size,
	loader_plan_t *out)
{
	ehdr_norm_t eh;
	phdr_norm_t ph;
	int i, have_min = 0;

	out->nseg = 0;
	if (len < 16)
		return -1;
	if (elf[0] != 0x7f || elf[1] != 'E' || elf[2] != 'L' || elf[3] != 'F')
		return -1;
	if (elf[5] != ELFDATA2LSB)
		return -1;
	if (ehdr_norm(elf, elf[4], len, &eh) < 0)
		return -1;
	if (eh.phoff > len ||
	    eh.phoff + eh.phnum * eh.phentsize > len)
		return -1;

	out->entry = eh.entry;
	out->phoff = eh.phoff;
	out->phentsize = (uint16_t)eh.phentsize;
	out->phnum = (uint16_t)eh.phnum;
	out->phdr_vaddr = 0;
	out->is_pie = (eh.type == ET_DYN);
	out->interp_off = 0;
	out->interp_len = 0;
	out->min_vaddr = 0;

	for (i = 0; i < (int)eh.phnum; i++) {
		phdr_norm(elf, eh.phoff + (uint64_t)i * eh.phentsize, elf[4], &ph);

		if (ph.p_type == PT_INTERP) {
			out->interp_off = ph.p_offset;
			out->interp_len = ph.p_filesz;
			continue;
		}
		if (ph.p_type != PT_LOAD)
			continue;
		if (out->nseg >= OV_MAX_SEG)
			return -1;

		loader_seg_t *s = &out->seg[out->nseg++];
		uint64_t vstart = page_down(ph.p_vaddr, page_size);
		uint64_t fstart = page_down(ph.p_offset, page_size);
		uint64_t file_end = page_up(ph.p_vaddr + ph.p_filesz, page_size);
		uint64_t mem_end = page_up(ph.p_vaddr + ph.p_memsz, page_size);

		s->map_addr = vstart;
		s->map_off = fstart;
		s->copy_len = (ph.p_offset + ph.p_filesz) - fstart;
		s->file_len = file_end - vstart;
		s->mem_len = mem_end - vstart;
		s->prot = 0;
		if (ph.p_flags & PF_R) s->prot |= OV_PROT_READ;
		if (ph.p_flags & PF_W) s->prot |= OV_PROT_WRITE;
		if (ph.p_flags & PF_X) s->prot |= OV_PROT_EXEC;

		if (!have_min || vstart < out->min_vaddr) {
			out->min_vaddr = vstart;
			have_min = 1;
		}
		/* phdrs are loaded if they fall within this segment's file range */
		if (eh.phoff >= ph.p_offset &&
		    eh.phoff + eh.phnum * eh.phentsize
			<= ph.p_offset + ph.p_filesz)
			out->phdr_vaddr = ph.p_vaddr + (eh.phoff
				- ph.p_offset);
	}
	return out->nseg ? 0 : -1;
}
