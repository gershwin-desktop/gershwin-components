/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * FreeBSD and NextBSD have no way to be told of a program's calls, so their
 * sites are patched. Libraries are patched as they are mapped, and a program
 * asking where it is hears its own path.
 */

#include "system.h"
#include "os.h"

#define AT_EXECPATH 15
#define AT_FDCWD (-100)
#define MAP_GUARD_FLAGS (MAP_ANONYMOUS | MAP_FIXED)
#define PROT_WRITE_READ 0x3
#define PROT_EXEC_BIT 0x4
#define CTL_KERN 1
#define KERN_PROC 14
#define KERN_PROC_PATHNAME 12
#define ERR_NOMEM 12

const struct ov_path_call ov_os_paths[] = {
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
const int ov_os_npaths = sizeof(ov_os_paths) / sizeof(ov_os_paths[0]);

int ov_os_handles(long nr)
{
	return nr == SYS_mmap || nr == SYS___sysctl;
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
	for (i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
		if (sys4(SYS_fstatat, AT_FDCWD, (long)names[i], (long)known, 0) == 0 &&
		    known[0] == mapped[0] && known[1] == mapped[1])
			return 1;
	}
	return 0;
}

static long mmap_as_asked(const long *a)
{
	return sys6(SYS_mmap, a[0], a[1], a[2], a[3], a[4], a[5]);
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
			return mmap_as_asked(a);
		pool = (uint64_t)addr;
		user = (pool + INTERCEPT_POOL_BYTES) & ~(uint64_t)(OV_PAGE - 1);
		if (intercept_pool_claim(pool, user - pool) != 0) {
			ov_os_munmap((void *)addr, (unsigned long)a[1] + INTERCEPT_POOL_BYTES);
			return mmap_as_asked(a);
		}
		return (long)user;
	}
	if ((a[2] & PROT_EXEC_BIT) && (int)a[4] >= 0 && !(flags & MAP_ANONYMOUS) &&
	    makes_the_calls((int)a[4]))
		return ov_map_code(a);
	return mmap_as_asked(a);
}

/* kern.proc.pathname of this process: the program, not the loader running it */
static int sysctl_hook(long *a, const char *program, long *result)
{
	const int *mib = (const int *)a[0];
	char *out = (char *)a[2];
	size_t *len = (size_t *)a[3];
	size_t n;

	if (!mib || a[1] != 4 || mib[0] != CTL_KERN || mib[1] != KERN_PROC ||
	    mib[2] != KERN_PROC_PATHNAME ||
	    (mib[3] != -1 && mib[3] != (int)sys0(SYS_getpid)) || !len)
		return 0;
	n = ov_length(program) + 1;
	*result = 0;
	if (out) {
		if (*len < n)
			*result = -ERR_NOMEM;
		else
			memcpy(out, program, n);
	}
	*len = n;
	return 1;
}

int ov_os_hook(long nr, long *a, const char *program, long *result)
{
	if (nr == SYS_mmap) {
		*result = map_hook(a);
		return 1;
	}
	return nr == SYS___sysctl && sysctl_hook(a, program, result);
}

int ov_os_overlays(const char *path)
{
	(void)path;
	return 0;
}

void ov_os_self(char *out, const unsigned long *aux, char **envp)
{
	const char *path = 0;
	size_t i;

	(void)envp;
	for (i = 0; aux[i]; i += 2) {
		if (aux[i] == AT_EXECPATH)
			path = (const char *)aux[i + 1];
	}
	if (!path)
		ov_die("the kernel does not say where this program is", 0);
	if (ov_os_realpath(path, out) < 0)
		ov_die("cannot find", path);
}

long ov_os_realpath(const char *path, char *out)
{
	return sys6(SYS___realpathat, AT_FDCWD, (long)path, (long)out, OV_PATH, 0, 0);
}

unsigned long ov_os_execname_tag(void)
{
	return AT_EXECPATH;
}

void ov_os_start(const char *program)
{
	(void)program;
}
