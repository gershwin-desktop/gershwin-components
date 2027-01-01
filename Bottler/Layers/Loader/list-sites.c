/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * list-sites FOLDER > TABLE
 *
 * Lists where the programs and libraries below a folder call the kernel (see
 * sites.h). An ordinary program, unlike the loader; it runs where the tree is
 * made. Calls whose number cannot be read, or without room to change them, are
 * named on standard error: whoever makes the tree has to see that none of them
 * reaches for a file.
 */

#define _GNU_SOURCE
#include <elf.h>
#include <err.h>
#include <fcntl.h>
#include <ftw.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include "ehranges.h"
#include "scan.h"
#include "sites.h"

#define PAGE 4096
#define MOST 65536

static lf_library_t *g_libraries;
static lf_site_t *g_sites;
static uint32_t g_library_count, g_site_count;
static size_t g_prefix;

static long read_at(void *ctx, void *buf, size_t n, uint64_t off)
{
	return pread(*(int *)ctx, buf, n, (off_t)off);
}

static void *get(size_t n)
{
	return calloc(1, n);
}

static void give(void *p, size_t n)
{
	(void)n;
	free(p);
}

static void add_segment(const char *path, int fd, const unsigned char *image, uint64_t size, const Elf64_Phdr *ph)
{
	static scan_site_t found[MOST];
	uint64_t from = ph->p_offset & ~(uint64_t)(PAGE - 1), end = ph->p_offset + ph->p_filesz;
	uint64_t seen = 0;
	eh_hint_t eh;
	scan_hint_t hint;
	size_t cap = 0;
	int have = 0, n, i;

	if (end > size) {
		errx(1, "a file is shorter than its header says");
	}
	if (eh_hint_load(read_at, &fd, get, give, &eh, &cap) == 0) {
		hint.vbase = eh_vaddr_of(&eh, from);
		if (hint.vbase != ~(uint64_t)0) {
			hint.rng = eh.rng;
			hint.n = eh.n;
			have = 1;
		}
	}
	n = scan_x86_64_h(image + from, end - from, found, MOST, have ? &hint : 0);
	if (n > MOST) {
		errx(1, "more than %d calls in one file", MOST);
	}
	g_sites = realloc(g_sites, (g_site_count + (size_t)n) * sizeof(*g_sites) + 1);
	if (!g_sites) {
		err(1, "sites");
	}
	for (i = 0; i < n; i++) {
		uint64_t call = found[i].offset + found[i].len - 2;
		lf_site_t *s;

		/* One found twice, or whose number is not known and that is too
		 * short to be changed, is left alone. */
		if (call < seen) {
			continue;
		}
		seen = call + 2;
		if (found[i].kind == SCAN_SITE_BARE) {
			fprintf(stderr, "%s: left alone at 0x%llx\n", path, (unsigned long long)(from + found[i].offset));
			continue;
		}
		s = &g_sites[g_site_count++];
		memset(s, 0, sizeof(*s));
		s->offset = (uint32_t)(from + found[i].offset);
		s->nr = (uint16_t)found[i].nr;
		s->kind = found[i].kind;
		s->len = found[i].len;
		s->pre = found[i].pre;
	}
	if (cap) {
		eh_hint_free(&eh, cap, give);
	}
}

static int add_file(const char *path, const struct stat *st, int kind, struct FTW *w)
{
	const unsigned char *image;
	const Elf64_Ehdr *eh;
	const Elf64_Phdr *ph;
	lf_library_t *l;
	int fd, i;

	(void)w;
	if (kind == FTW_DNR || kind == FTW_NS) {
		errx(1, "cannot read %s", path);
	}
	if (kind != FTW_F || !S_ISREG(st->st_mode) || st->st_size < (off_t)sizeof(*eh)) {
		return 0;
	}
	fd = open(path, O_RDONLY | O_CLOEXEC);
	if (fd < 0) {
		err(1, "%s", path);
	}
	image = mmap(0, (size_t)st->st_size, PROT_READ, MAP_PRIVATE, fd, 0);
	if (image == MAP_FAILED) {
		err(1, "%s", path);
	}
	eh = (const Elf64_Ehdr *)image;
	if (memcmp(image, ELFMAG, SELFMAG) == 0 && image[EI_CLASS] == ELFCLASS64 && eh->e_machine == EM_X86_64 &&
	    (eh->e_type == ET_DYN || eh->e_type == ET_EXEC)) {
		if (st->st_size > UINT32_MAX || eh->e_phoff + eh->e_phnum * sizeof(*ph) > (uint64_t)st->st_size) {
			errx(1, "%s is damaged or too large", path);
		}
		g_libraries = realloc(g_libraries, (g_library_count + 1) * sizeof(*l));
		if (!g_libraries) {
			err(1, "libraries");
		}
		l = &g_libraries[g_library_count++];
		l->key = lf_sites_key(path + g_prefix);
		l->size = (uint64_t)st->st_size;
		l->first = g_site_count;
		ph = (const Elf64_Phdr *)(image + eh->e_phoff);
		for (i = 0; i < eh->e_phnum; i++) {
			if (ph[i].p_type == PT_LOAD && (ph[i].p_flags & PF_X)) {
				add_segment(path, fd, image, (uint64_t)st->st_size, &ph[i]);
			}
		}
		l->count = g_site_count - l->first;
	}
	munmap((void *)image, (size_t)st->st_size);
	close(fd);
	return 0;
}

static int by_key(const void *a, const void *b)
{
	uint64_t x = ((const lf_library_t *)a)->key, y = ((const lf_library_t *)b)->key;

	return x < y ? -1 : x > y;
}

int main(int argc, char **argv)
{
	lf_sites_t head;
	uint32_t i;

	if (argc != 2) {
		errx(2, "usage: list-sites FOLDER > TABLE");
	}
	g_prefix = strlen(argv[1]);
	while (g_prefix > 1 && argv[1][g_prefix - 1] == '/') {
		argv[1][--g_prefix] = 0;
	}
	if (nftw(argv[1], add_file, 32, FTW_PHYS) != 0) {
		err(1, "%s", argv[1]);
	}
	qsort(g_libraries, g_library_count, sizeof(*g_libraries), by_key);
	for (i = 1; i < g_library_count; i++) {
		if (g_libraries[i].key == g_libraries[i - 1].key) {
			errx(1, "two files have the same key");
		}
	}
	head.magic = LF_SITES_MAGIC;
	head.libraries = g_library_count;
	head.sites = g_site_count;
	if (fwrite(&head, sizeof(head), 1, stdout) != 1 ||
	    fwrite(g_libraries, sizeof(*g_libraries), g_library_count, stdout) != g_library_count ||
	    fwrite(g_sites, sizeof(*g_sites), g_site_count, stdout) != g_site_count || fflush(stdout) != 0) {
		err(1, "table");
	}
	return 0;
}
