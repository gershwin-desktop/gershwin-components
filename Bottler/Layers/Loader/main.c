/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * loader PROGRAM [ARGUMENTS]
 *
 * Runs a Linux program with the libraries of one folder tree and with folders
 * stacked on each other, as the file named by LAYERED_FOLDERS describes (see
 * layers.c). Programs it starts from the same tree are run the same way.
 */

#include "system.h"
#include "stack.h"

#define SEEK_END 2

#define AT_PHDR 3
#define AT_PHENT 4
#define AT_PHNUM 5
#define AT_BASE 7
#define AT_ENTRY 9

extern void lf_enter(void *sp, void *entry);

static const unsigned char *map_file(const char *path, uint64_t *len)
{
	long fd = sys4(SYS_openat, LF_AT_FDCWD, (long)path, 0, 0), size, m;

	if (fd < 0) {
		lf_die("cannot open", path);
	}
	size = sys3(SYS_lseek, fd, 0, SEEK_END);
	m = size > 0 ? lf_os_mmap(0, (unsigned long)size, LF_PROT_READ, MAP_PRIVATE, (int)fd, 0) : -1;
	sys1(SYS_close, fd);
	if (size <= 0 || lf_mmap_failed((unsigned long)m)) {
		lf_die("cannot read", path);
	}
	*len = (uint64_t)size;
	return (const unsigned char *)m;
}

static int to_prot(int p)
{
	int r = 0;
	if (p & LF_PROT_READ) r |= 0x1;
	if (p & LF_PROT_WRITE) r |= 0x2;
	if (p & LF_PROT_EXEC) r |= 0x4;
	return r;
}

/*
 * Map an ELF image that is resident in memory. For a PIE/shared object a free
 * span is reserved so the kernel picks a base; the bias is applied to every
 * segment. For an ET_EXEC the bias is zero and segments land at fixed
 * addresses. Each segment is an anonymous copy, so the source may be any
 * readable bytes (our own file map) and the result runs from read-only media.
 */
static int load_object(const unsigned char *src, uint64_t len, loader_plan_t *pl,
	uint64_t *out_bias)
{
	uint64_t bias = 0, span, lo, hi;
	int i;
	uint64_t pool;

	if (loader_plan(src, len, LF_PAGE, pl) < 0)
		return -1;

	if (pl->is_pie) {
		lo = pl->seg[0].map_addr;
		hi = pl->seg[0].map_addr + pl->seg[0].mem_len;
		for (i = 1; i < pl->nseg; i++) {
			if (pl->seg[i].map_addr < lo)
				lo = pl->seg[i].map_addr;
			if (pl->seg[i].map_addr + pl->seg[i].mem_len > hi)
				hi = pl->seg[i].map_addr + pl->seg[i].mem_len;
		}
		span = hi - lo;
		/* keep room past the object for the trampolines that will patch it */
		pool = span;
		span += INTERCEPT_POOL_BYTES;
		long base = lf_os_mmap(0, span, 0 /* PROT_NONE */,
			MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
		if (lf_mmap_failed((unsigned long)base))
			return -1;
		bias = (uint64_t)(unsigned long)base - lo;
		/* make coverage: the stub's own reservation refused (no memory) */
		if (intercept_pool_claim((uint64_t)base + pool, INTERCEPT_POOL_BYTES) < 0)
			lf_die("no room for the patched system calls", 0);
	}

	for (i = 0; i < pl->nseg; i++) {
		loader_seg_t *s = &pl->seg[i];
		uint64_t addr = s->map_addr + bias;
		long m = lf_os_mmap((const void *)(uintptr_t)addr, s->mem_len,
			LF_PROT_READ | LF_PROT_WRITE,
			MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
		if (lf_mmap_failed((unsigned long)m) || (uint64_t)(unsigned long)m != addr)
			return -1;
		memcpy((void *)(uintptr_t)addr, src + s->map_off, s->copy_len);
	}
	*out_bias = bias;
	return 0;
}

/*
 * Apply final protections, then hand the object to the interception backend:
 * where every syscall can be trapped, nothing more is needed; where it cannot,
 * the object's own syscall stubs are rewritten here, before it runs.
 */
static int finalize_object(loader_plan_t *pl, uint64_t bias)
{
	int i;

	lf_dbgn("loader: finalize pl ", (long)pl);
	lf_dbgn("loader: finalize nseg ", pl->nseg);
	for (i = 0; i < pl->nseg && i < 4; i++) {
		lf_dbg("loader: seg");
		lf_dbgn("loader:  map ", (long)pl->seg[i].map_addr);
		lf_dbgn("  mem ", (long)pl->seg[i].mem_len);
		lf_dbgn("  prot ", (long)pl->seg[i].prot);
	}
	for (i = 0; i < pl->nseg; i++) {
		loader_seg_t *s = &pl->seg[i];
		uint64_t addr = s->map_addr + bias;
		if (to_prot(s->prot) != (LF_PROT_READ | LF_PROT_WRITE))
			if (sys3(SYS_mprotect, (long)addr, s->mem_len, to_prot(s->prot)) < 0)
				return -1;
	}
	lf_dbg("loader: patching object\n");
	if (lf_os_patch_object(bias, pl) < 0)
		return -1;
	lf_dbg("loader: object patched\n");
	return 0;
}


/* Takes a variable out of the environment; its value, or NULL. */
/* These lead to drivers, modules and libraries of the computer. */
static const char *const g_leading_away[] = {
	"LD_LIBRARY_PATH", "LD_PRELOAD", "LD_AUDIT", "LD_ORIGIN_PATH", "GCONV_PATH", "LIBGL_DRIVERS_PATH",
	"LIBVA_DRIVERS_PATH", "GBM_BACKENDS_PATH", "__EGL_VENDOR_LIBRARY_DIRS", "__EGL_VENDOR_LIBRARY_FILENAMES",
	"VK_ICD_FILENAMES", "VK_DRIVER_FILES", "VK_ADD_DRIVER_FILES", "VK_LAYER_PATH", "VK_ADD_LAYER_PATH",
	"VK_IMPLICIT_LAYER_PATH", "VK_ADD_IMPLICIT_LAYER_PATH", "GST_PLUGIN_PATH", "GST_PLUGIN_PATH_1_0",
	"GST_PLUGIN_SYSTEM_PATH", "GST_PLUGIN_SYSTEM_PATH_1_0", "GIO_EXTRA_MODULES", "GIO_MODULE_DIR",
	"OPENSSL_CONF", "OPENSSL_MODULES", "ALSA_PLUGIN_DIR", "OCL_ICD_FILENAMES", "OCL_ICD_VENDORS"
};

static const char *take_variable(char **envp, const char *name)
{
	size_t n = lf_length(name);
	const char *value = 0;
	int i, k;

	for (i = 0; envp[i]; ) {
		if (lf_begins(envp[i], name) && envp[i][n] == '=') {
			value = envp[i] + n + 1;
			for (k = i; envp[k]; k++) {
				envp[k] = envp[k + 1];
			}
		} else {
			i++;
		}
	}
	return value;
}

static unsigned char *make_stack(unsigned long *size)
{
	struct { uint64_t cur, max; } rl;
	unsigned char *stack;

	*size = 8UL << 20;
	if (sys4(SYS_prlimit64, 0, 3 /* RLIMIT_STACK */, 0, (long)&rl) == 0) {
		*size = rl.cur > (1ULL << 30) ? 1UL << 30
			: rl.cur < (128UL << 10) ? 128UL << 10
			: ((unsigned long)rl.cur + 4095) & ~4095UL;
	}
	stack = lf_memory(*size);
	if (!stack) {
		lf_die("no memory for the program's stack", 0);
	}
	return stack;
}

long stub_main(unsigned long *ksp)
{
	static char path[LF_PATH], loader[LF_PATH];
	long argc = (long)ksp[0], error;
	char **argv = (char **)&ksp[1], **envp = argv + argc + 1;
	const char *program, *file;
	const unsigned char *image, *ld;
	uint64_t length, bias = 0, ld_bias = 0;
	loader_plan_t plan, ld_plan;
	lf_auxv_t aux[48];
	unsigned long *a, stack_size;
	unsigned char *stack;
	uintptr_t sp;
	int i, naux = 0;

	for (i = 0; envp[i]; i++) {
	}
	a = (unsigned long *)(envp + i + 1);
	lf_os_setup_tls();
	for (i = 0; envp[i]; i++) {
		if (lf_equal(envp[i], "LAYERED_FOLDERS_DEBUG=1")) {
			lf_dbg_on(1);
		}
		if (lf_begins(envp[i], "LAYERED_FOLDERS=")) {
			lf_layers_read(envp[i] + 16);
		}
	}
	if (!lf_layers_root()[0]) {
		lf_die("LAYERED_FOLDERS names no file that describes the layers", 0);
	}
	/* Set when this program was started by one that runs here already, whose
	 * arguments are complete; otherwise the first argument is the program. */
	program = take_variable(envp, "LAYERED_FOLDERS_PROGRAM");
	if (!program) {
		if (argc < 2) {
			lf_die("no program was given", 0);
		}
		program = argv[1];
		argv++;
		argc--;
	}
	for (i = 0; i < (int)(sizeof(g_leading_away) / sizeof(g_leading_away[0])); i++) {
		take_variable(envp, g_leading_away[i]);
	}

	error = lf_layers_find(program, path);
	if (error < 0) {
		lf_die("there is no program", program);
	}
	lf_layers_set_program(program);
	lf_mapping_install();
	lf_layers_install();

	image = map_file(path, &length);
	if (load_object(image, length, &plan, &bias) < 0) {
		lf_die("cannot load", path);
	}
	if (!plan.interp_off) {
		lf_die("not a program with shared libraries", path);
	}
	file = (const char *)image + plan.interp_off;
	if (lf_layers_find(file, loader) < 0) {
		lf_die("the layers have no", file);
	}
	ld = map_file(loader, &length);
	if (load_object(ld, length, &ld_plan, &ld_bias) < 0 || finalize_object(&ld_plan, ld_bias) < 0 ||
	    finalize_object(&plan, bias) < 0) {
		lf_die("cannot load", loader);
	}

	stack = make_stack(&stack_size);
	for (; a[0] && naux < 40; a += 2) {
		aux[naux].type = a[0];
		aux[naux].val = a[1];
		switch (a[0]) {
		case AT_PHDR:  aux[naux].val = plan.phdr_vaddr + bias; break;
		case AT_PHENT: aux[naux].val = plan.phentsize; break;
		case AT_PHNUM: aux[naux].val = plan.phnum; break;
		case AT_ENTRY: aux[naux].val = plan.entry + bias; break;
		case AT_BASE:  aux[naux].val = ld_bias; break;
		}
		naux++;
	}
	sp = stack_build(stack, stack_size, (int)argc, argv, envp, aux, naux, 0);
	if (!sp) {
		lf_die("the arguments and the environment are too long", 0);
	}
	lf_enter((void *)sp, (void *)(uintptr_t)(ld_plan.entry + ld_bias));
	return 127;
}
