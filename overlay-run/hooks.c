/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The calls that are answered differently: every name below FROM is taken
 * below TO, libraries are patched as they are mapped, programs run from TO
 * stay in the overlay, and a program asking where it is hears its own path.
 */

#include "system.h"
#include "redirect.h"
#include "scan.h"

#define MAP_GUARD_FLAGS (MAP_ANONYMOUS | MAP_FIXED)
#define PROT_WRITE_READ 0x3
#define PROT_EXEC_BIT 0x4
#define O_RDONLY 0
#define CTL_KERN 1
#define KERN_PROC 14
#define KERN_PROC_PATHNAME 12
#define ERR_NAMETOOLONG 63
#define ERR_NOMEM 12
#define SCRATCH (64 * 1024)

static const char *g_self, *g_from, *g_to, *g_program;

/* which arguments of which calls name a file */
static const struct {
	short nr;
	unsigned char first, second; /* argument number + 1, 0 for none */
} g_paths[] = {
	{ SYS_open, 1, 0 }, { SYS_link, 1, 2 }, { SYS_unlink, 1, 0 },
	{ SYS_chdir, 1, 0 }, { SYS_chmod, 1, 0 }, { SYS_chown, 1, 0 },
	{ SYS_access, 1, 0 }, { SYS_chflags, 1, 0 }, { SYS_symlink, 2, 0 },
	{ SYS_readlink, 1, 0 }, { SYS_rename, 1, 2 }, { SYS_mkfifo, 1, 0 },
	{ SYS_mkdir, 1, 0 }, { SYS_rmdir, 1, 0 }, { SYS_utimes, 1, 0 },
	{ SYS_pathconf, 1, 0 }, { SYS_lchown, 1, 0 }, { SYS_lchmod, 1, 0 },
	{ SYS_lutimes, 1, 0 }, { SYS_eaccess, 1, 0 }, { SYS_lchflags, 1, 0 },
	{ SYS_truncate, 1, 0 }, { SYS_faccessat, 2, 0 },
	{ SYS_fchmodat, 2, 0 }, { SYS_fchownat, 2, 0 },
	{ SYS_futimesat, 2, 0 }, { SYS_linkat, 2, 4 }, { SYS_mkdirat, 2, 0 },
	{ SYS_mkfifoat, 2, 0 }, { SYS_openat, 2, 0 },
	{ SYS_readlinkat, 2, 0 }, { SYS_renameat, 2, 4 },
	{ SYS_symlinkat, 3, 0 }, { SYS_unlinkat, 2, 0 },
	{ SYS_lpathconf, 1, 0 }, { SYS_utimensat, 2, 0 },
	{ SYS_fstatat, 2, 0 }, { SYS_statfs, 1, 0 }, { SYS_mknodat, 2, 0 },
	{ SYS___realpathat, 2, 0 },
};

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

int handlers_have(long nr)
{
	size_t i;

	if (nr == SYS_mmap || nr == SYS_execve || nr == SYS___sysctl)
		return 1;
	for (i = 0; i < COUNT(g_paths); i++) {
		if (g_paths[i].nr == nr)
			return 1;
	}
	return 0;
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
		r = ov_redirect((const char *)a[first], g_from, g_to, one, sizeof(one));
		if (r < 0)
			return -ERR_NAMETOOLONG;
		if (r > 0)
			a[first] = (long)one;
	}
	if (second >= 0 && a[second]) {
		r = ov_redirect((const char *)a[second], g_from, g_to, two, sizeof(two));
		if (r < 0)
			return -ERR_NAMETOOLONG;
		if (r > 0)
			a[second] = (long)two;
	}
	return raw(nr, a);
}

/* A name the kernel cannot read is left for the kernel to refuse. */
static int under(const char *path, const char *dir)
{
	char probe;
	size_t i;

	if (!path || sys3(SYS_readlink, (long)path, (long)&probe, 1) == -14)
		return 0;
	for (i = 0; dir[i]; i++) {
		if (path[i] != dir[i])
			return 0;
	}
	return !path[i] || path[i] == '/';
}

/*
 * A program's names reach the kernel through these. Other code is left as it
 * is: telling calls from data in it is guesswork, and a wrong guess in a large
 * library breaks the program in ways that show much later.
 */
static int makes_the_calls(int fd)
{
	static const char *const names[] = {
		"/lib/libc.so.7", "/lib/libsys.so.7", "/lib/libthr.so.3",
	};
	uint64_t mapped[32], known[32]; /* struct stat: device, then file number */
	size_t i;

	if (sys2(SYS_fstat, fd, (long)mapped) < 0)
		return 0;
	for (i = 0; i < COUNT(names); i++) {
		if (sys4(SYS_fstatat, -100, (long)names[i], (long)known, 0) == 0 &&
		    known[0] == mapped[0] && known[1] == mapped[1])
			return 1;
	}
	return 0;
}

/*
 * The dynamic loader reserves the address space of an object before it fills
 * it. The front of that reservation is the only memory certainly in reach of
 * the object and unused by the program, so the trampolines go there. Code is
 * patched in a private mapping of the file: only patched pages stop being
 * shared with other processes.
 */
static long map_hook(long *a)
{
	long flags = a[3], addr;

	if (a[4] == -1 && a[2] == OV_PROT_NONE && (flags & MAP_GUARD_FLAGS) == MAP_ANONYMOUS) {
		uint64_t pool, user;

		addr = ov_os_mmap((const void *)a[0], (unsigned long)a[1] + INTERCEPT_POOL_BYTES,
			PROT_WRITE_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
		if (ov_mmap_failed((unsigned long)addr))
			return raw(SYS_mmap, a);
		pool = (uint64_t)addr;
		user = (pool + INTERCEPT_POOL_BYTES) & ~(uint64_t)(OV_PAGE - 1);
		if (intercept_pool_claim(pool, user - pool) != 0) {
			ov_os_munmap((void *)addr, (unsigned long)a[1] + INTERCEPT_POOL_BYTES);
			return raw(SYS_mmap, a);
		}
		return (long)user;
	}
	if ((a[2] & PROT_EXEC_BIT) && (int)a[4] >= 0 && !(flags & MAP_ANONYMOUS) &&
	    makes_the_calls((int)a[4])) {
		int bare = 0;

		addr = ov_os_mmap((const void *)a[0], (unsigned long)a[1], PROT_WRITE_READ,
			(int)flags, (int)a[4], (uint64_t)a[5]);
		if (ov_mmap_failed((unsigned long)addr))
			return addr;
		intercept_patch_range2((unsigned char *)addr, (size_t)a[1], &bare);
		if (sys3(SYS_mprotect, addr, a[1], a[2]) < 0)
			ov_die("cannot protect patched code", 0);
		return addr;
	}
	return raw(SYS_mmap, a);
}

/* The argument and environment vectors of a program that stays overlaid. */
static long exec_self(char **head, int nhead, char **argv, char **envp,
	const char *program)
{
	static const char key[] = "OVERLAY_PROGRAM=";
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
	env[ne++] = var;
	for (i = 0; envp && envp[i] && ne + 1 < SCRATCH / 4 / sizeof(char *); i++) {
		if (memcmp(envp[i], key, sizeof(key) - 1) != 0)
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
	r = ov_redirect(path, g_from, g_to, name, sizeof(name));
	if (r < 0)
		return -ERR_NAMETOOLONG;
	if (r == 0) {
		if (!under(path, g_to))
			return raw(SYS_execve, a);
		for (i = 0; path[i] && i < OV_PATH - 1; i++)
			name[i] = path[i];
		name[i] = 0;
	}
	fd = sys3(SYS_open, (long)name, O_RDONLY, 0);
	if (fd < 0)
		return fd;
	got = sys3(SYS_read, fd, (long)head, sizeof(head) - 1);
	sys1(SYS_close, fd);
	if (got < 0)
		return got;
	head[got] = 0;
	if (got < 2 || head[0] != '#' || head[1] != '!')
		return exec_self(0, 0, (char **)a[1], (char **)a[2], name);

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
	r = ov_redirect(head + i, g_from, g_to, interp, sizeof(interp));
	if (r < 0)
		return -ERR_NAMETOOLONG;
	if (r == 0) {
		int k;

		for (k = 0; head[i + k] && k < OV_PATH - 1; k++)
			interp[k] = head[i + k];
		interp[k] = 0;
	}
	lead[nlead++] = interp;
	if (option)
		lead[nlead++] = option;
	lead[nlead++] = name;
	return exec_self(lead, nlead, (char **)a[1], (char **)a[2], interp);
}

/* kern.proc.pathname of this process: the program, not the loader running it */
static int sysctl_hook(long *a, long *result)
{
	const int *mib = (const int *)a[0];
	char *out = (char *)a[2];
	size_t *len = (size_t *)a[3];
	size_t n;

	if (!mib || a[1] != 4 || mib[0] != CTL_KERN || mib[1] != KERN_PROC ||
	    mib[2] != KERN_PROC_PATHNAME ||
	    (mib[3] != -1 && mib[3] != (int)sys0(SYS_getpid)) || !len)
		return 0;
	n = ov_length(g_program) + 1;
	*result = 0;
	if (out) {
		if (*len < n)
			*result = -ERR_NOMEM;
		else
			memcpy(out, g_program, n);
	}
	*len = n;
	return 1;
}

long ov_dispatch(long nr, long *args)
{
	long a[6], result;
	size_t i;

	for (i = 0; i < 6; i++)
		a[i] = args[i];
	if (nr == SYS_mmap)
		return map_hook(a);
	if (nr == SYS_execve)
		return exec_hook(a);
	if (nr == SYS___sysctl && sysctl_hook(a, &result))
		return result;
	for (i = 0; i < COUNT(g_paths); i++) {
		int first, second;

		if (g_paths[i].nr != nr)
			continue;
		first = g_paths[i].first - 1;
		second = g_paths[i].second - 1;
		if (under((const char *)a[first], g_from) ||
		    (second >= 0 && under((const char *)a[second], g_from)))
			return run_redirected(nr, a, first, second);
		break;
	}
	return raw(nr, a);
}

void ov_hooks_install(const char *self, const char *from, const char *to,
	const char *program)
{
	g_self = self;
	g_from = from;
	g_to = to;
	g_program = program;
}
