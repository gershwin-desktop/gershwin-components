/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The calls that are answered differently on every system: each name below a
 * FROM folder is taken below its TO folder, and programs started from there
 * stay in the overlay.
 */

#include "system.h"
#include "redirect.h"
#include "os.h"
#include "scan.h"
#include "ehranges.h"

#define O_RDONLY 0
#define PROT_WRITE_READ 0x3
#define AT_FDCWD (-100)
#define X_OK 1
#define ERR_NOEXEC 8
#define ERR_ACCES 13
#define ERR_NOMEM 12
#define ERR_FAULT 14
#ifdef __linux__
#define ERR_NAMETOOLONG 36
#else
#define ERR_NAMETOOLONG 63
#endif
#define SCRATCH (64 * 1024)

static const char *g_self, *g_setting, *g_program;
static const struct ov_map *g_map;

static long read_at(void *fd, void *buf, size_t len, uint64_t off)
{
	return sys4(SYS_pread, *(int *)fd, (long)buf, (long)len, (long)off);
}

static void *table_memory(size_t len)
{
	long m = ov_os_mmap(0, len, PROT_WRITE_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

	return ov_mmap_failed((unsigned long)m) ? 0 : (void *)m;
}

static void table_free(void *p, size_t len)
{
	ov_os_munmap(p, len);
}

void ov_patch_code(unsigned char *text, size_t len, int fd, uint64_t off)
{
	eh_hint_t eh;
	scan_hint_t hint;
	size_t cap = 0;
	uint64_t at = ~(uint64_t)0;
	int bare = 0, have;

	/*
	 * The unwind tables say where functions are, which keeps data in the
	 * text from being taken for a call. Objects without them are scanned
	 * by instruction patterns alone.
	 */
	have = eh_hint_load(read_at, &fd, table_memory, table_free, &eh, &cap) == 0;
	if (have)
		at = eh_vaddr_of(&eh, off);
	if (at != ~(uint64_t)0 && !eh_hint_describes(&eh, at, len))
		at = ~(uint64_t)0;
	if (at != ~(uint64_t)0) {
		hint.rng = eh.rng;
		hint.n = eh.n;
		hint.vbase = at;
	}
	/* code left unpatched would read the wrong files without a word */
	if (intercept_patch_range_h(text, len, &bare, at != ~(uint64_t)0 ? &hint : 0) < 0)
		ov_die("cannot patch the code of the program", 0);
	if (have)
		eh_hint_free(&eh, cap, table_free);
}

long ov_map_code(const long *a)
{
	long addr, r;

	addr = ov_os_mmap((const void *)a[0], (unsigned long)a[1], PROT_WRITE_READ,
		(int)a[3], (int)a[4], (uint64_t)a[5]);
	if (ov_mmap_failed((unsigned long)addr))
		return addr;
	ov_patch_code((unsigned char *)addr, (size_t)a[1], (int)a[4], (uint64_t)a[5]);
	r = sys3(SYS_mprotect, addr, a[1], a[2]);
	/*
	 * SELinux refuses to run a file's pages once they were written. The
	 * same bytes in anonymous memory only need the right to run code.
	 */
	if (r == -ERR_ACCES) {
		long copy = ov_os_mmap(0, (unsigned long)a[1], PROT_WRITE_READ,
			MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

		if (!ov_mmap_failed((unsigned long)copy)) {
			memcpy((void *)copy, (void *)addr, (size_t)a[1]);
			if (ov_os_mmap((const void *)addr, (unsigned long)a[1], PROT_WRITE_READ,
					MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) == addr) {
				memcpy((void *)addr, (void *)copy, (size_t)a[1]);
				r = sys3(SYS_mprotect, addr, a[1], a[2]);
			}
			ov_os_munmap((void *)copy, (unsigned long)a[1]);
		}
	}
	if (r < 0)
		ov_die("cannot protect patched code", 0);
	return addr;
}

static long raw(long nr, const long *a)
{
	return sys6(nr, a[0], a[1], a[2], a[3], a[4], a[5]);
}

/* Kept out of its caller so that only a matching name takes the stack room. */
static __attribute__((noinline)) long run_redirected(long nr, long *a,
	int first, int second)
{
	char one[OV_PATH], two[OV_PATH];
	int r;

	if (first >= 0 && a[first]) {
		r = ov_redirect(g_map, (const char *)a[first], one, sizeof(one));
		if (r < 0)
			return -ERR_NAMETOOLONG;
		if (r > 0)
			a[first] = (long)one;
	}
	if (second >= 0 && a[second]) {
		r = ov_redirect(g_map, (const char *)a[second], two, sizeof(two));
		if (r < 0)
			return -ERR_NAMETOOLONG;
		if (r > 0)
			a[second] = (long)two;
	}
	return raw(nr, a);
}

/* A name the kernel cannot read is left for the kernel to refuse. */
static int readable(const char *path)
{
	char probe;

	return path && sys3(SYS_readlink, (long)path, (long)&probe, 1) != -ERR_FAULT;
}

static int under(const char *path, const char *dir)
{
	size_t i;

	for (i = 0; dir[i]; i++) {
		if (path[i] != dir[i])
			return 0;
	}
	return !path[i] || path[i] == '/';
}

static int under_map(const char *path, const char *const *dirs)
{
	int i;

	if (!readable(path))
		return 0;
	for (i = 0; i < g_map->n; i++) {
		if (under(path, dirs[i]))
			return 1;
	}
	return 0;
}

/* The argument and environment vectors of a program that stays overlaid. */
static long exec_self(char **head, int nhead, char **argv, char **envp,
	const char *program)
{
	static const char key[] = "OVERLAY_PROGRAM=";
	static const char map[] = "OVERLAY_MAP=";
	char **args, **env, *var, *scratch;
	long r, m;
	size_t n, i, na = 0, ne = 0;

	/*
	 * Mapped, not on the stack: the caller may be a child of posix_spawn
	 * with a stack of a few kilobytes that shares its parent's memory.
	 */
	m = ov_os_mmap(0, SCRATCH, PROT_WRITE_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	if (ov_mmap_failed((unsigned long)m))
		return -ERR_NOMEM;
	scratch = (char *)m;
	args = (char **)scratch;
	env = args + SCRATCH / 4 / sizeof(char *);
	var = scratch + SCRATCH / 2;
	n = ov_length(program);
	if (n + sizeof(key) > SCRATCH / 2) {
		ov_os_munmap(scratch, SCRATCH);
		return -ERR_NAMETOOLONG;
	}
	memcpy(var, key, sizeof(key) - 1);
	memcpy(var + sizeof(key) - 1, program, n + 1);
	for (i = 0; i < (size_t)nhead; i++)
		args[na++] = head[i];
	/* a script's head replaces the first argument, a program keeps it */
	for (i = nhead && argv && argv[0] ? 1 : 0;
	     argv && argv[i] && na + 1 < SCRATCH / 4 / sizeof(char *); i++)
		args[na++] = argv[i];
	args[na] = 0;
	/* also into the environment of a program that emptied its own */
	env[ne++] = var;
	env[ne++] = (char *)g_setting;
	for (i = 0; envp && envp[i] && ne + 1 < SCRATCH / 4 / sizeof(char *); i++) {
		if (memcmp(envp[i], key, sizeof(key) - 1) != 0 &&
		    memcmp(envp[i], map, sizeof(map) - 1) != 0)
			env[ne++] = envp[i];
	}
	env[ne] = 0;
	r = sys3(SYS_execve, (long)g_self, (long)args, (long)env);
	ov_os_munmap(scratch, SCRATCH);
	return r;
}

static __attribute__((noinline)) long exec_hook(long *a)
{
	const char *path = (const char *)a[0];
	char name[OV_PATH], head[256], interp[OV_PATH];
	char *lead[3], *option;
	long fd, got;
	int r, nlead = 0, i, j;

	if (!path)
		return raw(SYS_execve, a);
	r = ov_redirect(g_map, path, name, sizeof(name));
	if (r < 0)
		return -ERR_NAMETOOLONG;
	if (r == 0) {
		if (!under_map(path, g_map->to) && !ov_os_overlays(path)) {
			return raw(SYS_execve, a);
		}
		for (i = 0; path[i] && i < OV_PATH - 1; i++)
			name[i] = path[i];
		name[i] = 0;
	}
	/* the kernel's own refusals, which the loader would not make */
	got = sys4(SYS_faccessat, AT_FDCWD, (long)name, X_OK, 0);
	if (got < 0)
		return got;
	fd = sys3(SYS_open, (long)name, O_RDONLY, 0);
	if (fd < 0)
		return fd;
	got = sys3(SYS_read, fd, (long)head, sizeof(head) - 1);
	sys1(SYS_close, fd);
	if (got < 0)
		return got;
	head[got] = 0;
	if (got >= 4 && memcmp(head, "\177ELF", 4) == 0)
		return exec_self(0, 0, (char **)a[1], (char **)a[2], name);
	/* a shell runs what is refused this way as its own script */
	if (got < 2 || head[0] != '#' || head[1] != '!')
		return -ERR_NOEXEC;

	/* the kernel would start the interpreter outside the overlay */
	for (i = 2; head[i] == ' ' || head[i] == '\t'; i++)
		;
	for (j = i; head[j] && head[j] != ' ' && head[j] != '\t' && head[j] != '\n'; j++)
		;
	option = 0;
	if (head[j] == ' ' || head[j] == '\t') {
		head[j++] = 0;
		while (head[j] == ' ' || head[j] == '\t')
			j++;
		if (head[j] && head[j] != '\n')
			option = head + j;
		while (head[j] && head[j] != '\n')
			j++;
	}
	head[j] = 0;
	r = ov_redirect(g_map, head + i, interp, sizeof(interp));
	if (r < 0)
		return -ERR_NAMETOOLONG;
	if (r == 0) {
		int k;

		for (k = 0; head[i + k] && k < OV_PATH - 1; k++)
			interp[k] = head[i + k];
		interp[k] = 0;
		/* a host script of an interpreter only the kernel can run */
		if (!under_map(name, g_map->to) && !ov_os_overlays(interp)) {
			return raw(SYS_execve, a);
		}
	}
	lead[nlead++] = interp;
	if (option)
		lead[nlead++] = option;
	lead[nlead++] = name;
	return exec_self(lead, nlead, (char **)a[1], (char **)a[2], interp);
}

long ov_dispatch(long nr, long *args)
{
	long a[6], result;
	int i;

	for (i = 0; i < 6; i++)
		a[i] = args[i];
	if (ov_os_hook(nr, a, g_program, &result))
		return result;
	if (nr == SYS_execve)
		return exec_hook(a);
	for (i = 0; i < ov_os_npaths; i++) {
		int first, second;

		if (ov_os_paths[i].nr != nr)
			continue;
		first = ov_os_paths[i].first - 1;
		second = ov_os_paths[i].second - 1;
		if (under_map((const char *)a[first], g_map->from) ||
		    (second >= 0 && under_map((const char *)a[second], g_map->from)))
			return run_redirected(nr, a, first, second);
		break;
	}
	return raw(nr, a);
}

int handlers_have(long nr)
{
	int i;

	if (nr == SYS_execve || ov_os_handles(nr))
		return 1;
	for (i = 0; i < ov_os_npaths; i++) {
		if (ov_os_paths[i].nr == nr)
			return 1;
	}
	return 0;
}

void ov_hooks_install(const char *self, const struct ov_map *map,
	const char *setting, const char *program)
{
	g_self = self;
	g_map = map;
	g_setting = setting;
	g_program = program;
}
