/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * overlay-run: run a program with one folder of the file system taken from
 * another, without root rights or a mount.
 *
 *   OVERLAY_MAP=/usr/local=/path/to/usr/local
 *   OVERLAY_PROGRAM=/usr/local/bin/program
 *   overlay-run [arguments]
 *
 * Settings travel in the environment so that the argument vector the kernel
 * made can be handed to the dynamic loader as it is.
 */

#include "system.h"
#include "redirect.h"
#include "os.h"

#define AT_PHDR 3
#define AT_PHENT 4
#define AT_PHNUM 5
#define AT_BASE 7
#define AT_ENTRY 9
#define O_RDONLY 0
#define SEEK_END 2

extern void ov_enter(void *sp, void *entry);
extern unsigned long ov_entry_sp;

static char g_setting[OV_PATH], g_spec[OV_PATH], g_program[OV_PATH], g_self[OV_PATH];
static char g_interpreter[OV_PATH];
static struct ov_map g_map;

static const char *variable(char **envp, const char *name)
{
	size_t n = ov_length(name), i;

	for (i = 0; envp[i]; i++) {
		if (memcmp(envp[i], name, n) == 0 && envp[i][n] == '=')
			return envp[i] + n + 1;
	}
	return 0;
}

static void copy(char *to, const char *from, const char *what)
{
	size_t n = ov_length(from);

	if (n >= OV_PATH)
		ov_die("name too long", what);
	memcpy(to, from, n + 1);
}

/* The mapped dynamic loader the program names, taken from the overlay. */
static void interpreter(const char *path, char *out)
{
	static loader_plan_t pl;
	char named[OV_PATH], head[OV_PAGE];
	long fd, got, n;

	fd = sys3(SYS_open, (long)path, O_RDONLY, 0);
	if (fd < 0)
		ov_die("cannot open", path);
	got = sys3(SYS_read, fd, (long)head, sizeof(head));
	sys1(SYS_close, fd);
	if (got <= 0 || loader_plan((const unsigned char *)head, (size_t)got, OV_PAGE, &pl) < 0)
		ov_die("not a program", path);
	out[0] = 0;
	if (!pl.interp_off)
		return;
	if (pl.interp_len >= OV_PATH || pl.interp_off + pl.interp_len > (uint64_t)got)
		ov_die("cannot tell the dynamic loader of", path);
	memcpy(named, head + pl.interp_off, pl.interp_len);
	named[pl.interp_len] = 0;
	n = ov_redirect(&g_map, named, out, OV_PATH);
	if (n < 0)
		ov_die("name too long", named);
	if (n == 0)
		copy(out, named, named);
}

/* Maps a program or the dynamic loader, patching its system calls if needed. */
static void load(const char *path, loader_plan_t *pl, uint64_t *bias)
{
	long fd, size, m, base;
	uint64_t lo, hi;
	int i;

	fd = sys3(SYS_open, (long)path, O_RDONLY, 0);
	if (fd < 0)
		ov_die("cannot open", path);
	size = sys3(SYS_lseek, fd, 0, SEEK_END);
	if (size <= 0)
		ov_die("cannot read", path);
	m = ov_os_mmap(0, (unsigned long)size, OV_PROT_READ, MAP_PRIVATE, (int)fd, 0);
	if (ov_mmap_failed((unsigned long)m))
		ov_die("cannot map", path);
	if (loader_plan((const unsigned char *)m, (size_t)size, OV_PAGE, pl) < 0)
		ov_die("not a program", path);
	*bias = 0;
	if (pl->is_pie) {
		lo = pl->seg[0].map_addr;
		hi = lo + pl->seg[0].mem_len;
		for (i = 1; i < pl->nseg; i++) {
			if (pl->seg[i].map_addr < lo)
				lo = pl->seg[i].map_addr;
			if (pl->seg[i].map_addr + pl->seg[i].mem_len > hi)
				hi = pl->seg[i].map_addr + pl->seg[i].mem_len;
		}
		base = ov_os_mmap(0, hi - lo + INTERCEPT_POOL_BYTES, OV_PROT_NONE,
			MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
		if (ov_mmap_failed((unsigned long)base))
			ov_die("no memory for", path);
		*bias = (uint64_t)base - lo;
		if (intercept_pool_claim((uint64_t)base + (hi - lo), INTERCEPT_POOL_BYTES) < 0)
			ov_die("no room for trampolines", path);
	}
	for (i = 0; i < pl->nseg; i++) {
		loader_seg_t *s = &pl->seg[i];
		uint64_t addr = s->map_addr + *bias;
		long got = ov_os_mmap((const void *)addr, s->mem_len,
			OV_PROT_READ | OV_PROT_WRITE,
			MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);

		if (ov_mmap_failed((unsigned long)got) || (uint64_t)got != addr)
			ov_die("cannot place", path);
		memcpy((void *)addr, (const char *)m + s->map_off, s->copy_len);
	}
	for (i = 0; i < pl->nseg; i++) {
		loader_seg_t *s = &pl->seg[i];
		uint64_t addr = s->map_addr + *bias;
		if (sys3(SYS_mprotect, (long)addr, s->mem_len, s->prot) < 0)
			ov_die("cannot protect", path);
		if (s->prot & OV_PROT_EXEC)
			ov_patch_code((unsigned char *)addr, s->file_len, (int)fd, s->map_off);
	}
	ov_os_munmap((void *)m, (unsigned long)size);
	sys1(SYS_close, fd);
}

long loader_main(unsigned long *ksp)
{
	static loader_plan_t ppl, ipl;
	uint64_t pbias, ibias = 0;
	unsigned long *aux;
	char **argv, **envp;
	const char *map, *program;
	char real[OV_PATH];
	long argc, n;
	int i;

	ksp = ov_os_stack_args(ksp);
	argc = (long)ksp[0];
	argv = (char **)&ksp[1];
	envp = argv + argc + 1;
	ov_dbg_on(variable(envp, "OVERLAY_DEBUG") != 0);
	for (i = 0; envp[i]; i++)
		;
	aux = (unsigned long *)(envp + i + 1);
	ov_os_self(g_self, aux, envp);

	map = variable(envp, "OVERLAY_MAP");
	program = variable(envp, "OVERLAY_PROGRAM");
	if (!map || !program)
		ov_die("OVERLAY_MAP=FROM=TO[:FROM=TO] and OVERLAY_PROGRAM=PATH are needed", 0);
	/* the program may overwrite its environment, so both are copies */
	copy(g_setting, map - 12, "OVERLAY_MAP");
	copy(g_spec, map, "OVERLAY_MAP");
	if (ov_map_parse(&g_map, g_spec) < 0)
		ov_die("OVERLAY_MAP is not FROM=TO of absolute folders", map);
	n = ov_redirect(&g_map, program, real, sizeof(real));
	if (n < 0)
		ov_die("name too long", program);
	if (n == 0)
		copy(real, program, program);
	/* a program finds its own files from its real path, links followed */
	if (ov_os_realpath(real, g_program) < 0)
		ov_die("cannot find", real);

	interpreter(g_program, g_interpreter);
	ov_hooks_install(g_self, &g_map, g_setting, g_program);
	load(g_program, &ppl, &pbias);
	if (g_interpreter[0]) {
		load(g_interpreter, &ipl, &ibias);
		n = (long)(ipl.entry + ibias);
	} else {
		n = (long)(ppl.entry + pbias);
	}

	/* started by this loader's name: the program should see its own */
	if (argc > 0 && ov_length(argv[0]) >= 11) {
		const char *tail = argv[0] + ov_length(argv[0]) - 11;

		if (memcmp(tail, "overlay-run", 12) == 0)
			argv[0] = g_program;
	}
	/*
	 * The dynamic loader reads its vectors off the stack the kernel made, so
	 * those are corrected in place and the program starts on that stack.
	 */
	for (i = 0; aux[i]; i += 2) {
		switch (aux[i]) {
		case AT_PHDR:     aux[i + 1] = ppl.phdr_vaddr + pbias; break;
		case AT_PHENT:    aux[i + 1] = ppl.phentsize; break;
		case AT_PHNUM:    aux[i + 1] = ppl.phnum; break;
		case AT_ENTRY:    aux[i + 1] = ppl.entry + pbias; break;
		case AT_BASE:     aux[i + 1] = ibias; break;
		}
		if (aux[i] == ov_os_execname_tag())
			aux[i + 1] = (unsigned long)g_program;
	}
	ov_os_start(g_program);
	ov_enter((void *)ov_entry_sp, (void *)n);
	return 127;
}
