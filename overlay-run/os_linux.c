/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Linux, and the Linux layer of the BSDs, which has no seccomp: the call sites
 * of every object are patched, the libraries' as they are mapped.
 */

#include "system.h"
#include "os.h"

#define AT_FDCWD (-100)
#define AT_EXECFN 31
#define O_RDONLY 0
#define O_PATH_CLOEXEC 012000000
#define PR_SET_NAME 15
#define PROT_EXEC_BIT 0x4
#define ERR_INVAL 22
#define ERR_NOSYS 38

const struct ov_path_call ov_os_paths[] = {
	{ SYS_open, 1, 0 }, { SYS_stat, 1, 0 }, { SYS_lstat, 1, 0 },
	{ SYS_access, 1, 0 }, { SYS_truncate, 1, 0 }, { SYS_chdir, 1, 0 },
	{ SYS_rename, 1, 2 }, { SYS_mkdir, 1, 0 }, { SYS_rmdir, 1, 0 },
	{ SYS_creat, 1, 0 }, { SYS_link, 1, 2 }, { SYS_unlink, 1, 0 },
	{ SYS_symlink, 2, 0 }, { SYS_readlink, 1, 0 }, { SYS_chmod, 1, 0 },
	{ SYS_chown, 1, 0 }, { SYS_lchown, 1, 0 }, { SYS_utime, 1, 0 },
	{ SYS_mknod, 1, 0 }, { SYS_statfs, 1, 0 }, { SYS_setxattr, 1, 0 },
	{ SYS_lsetxattr, 1, 0 }, { SYS_getxattr, 1, 0 },
	{ SYS_lgetxattr, 1, 0 }, { SYS_listxattr, 1, 0 },
	{ SYS_llistxattr, 1, 0 }, { SYS_removexattr, 1, 0 },
	{ SYS_lremovexattr, 1, 0 }, { SYS_utimes, 1, 0 },
	{ SYS_inotify_add_watch, 2, 0 }, { SYS_openat, 2, 0 },
	{ SYS_mkdirat, 2, 0 }, { SYS_mknodat, 2, 0 }, { SYS_fchownat, 2, 0 },
	{ SYS_futimesat, 2, 0 }, { SYS_newfstatat, 2, 0 },
	{ SYS_unlinkat, 2, 0 }, { SYS_renameat, 2, 4 }, { SYS_linkat, 2, 4 },
	{ SYS_symlinkat, 3, 0 }, { SYS_readlinkat, 2, 0 },
	{ SYS_fchmodat, 2, 0 }, { SYS_faccessat, 2, 0 },
	{ SYS_utimensat, 2, 0 }, { SYS_renameat2, 2, 4 }, { SYS_statx, 2, 0 },
	{ SYS_openat2, 2, 0 }, { SYS_faccessat2, 2, 0 },
	{ SYS_fchmodat2, 2, 0 },
};
const int ov_os_npaths = sizeof(ov_os_paths) / sizeof(ov_os_paths[0]);

int ov_os_handles(long nr)
{
	return nr == SYS_mmap || nr == SYS_execveat;
}

static int same(const char *a, const char *b)
{
	while (*a && *a == *b) {
		a++;
		b++;
	}
	return *a == *b;
}

/* Is this argument the link that names the running program? */
static int self_link(long arg)
{
	char probe;

	return arg && sys3(SYS_readlink, arg, (long)&probe, 1) != -14 &&
		same((const char *)arg, "/proc/self/exe");
}

static long read_link(char *out, long cap, const char *program)
{
	long n = (long)ov_length(program);

	if (cap <= 0)
		return -ERR_INVAL;
	if (n > cap)
		n = cap;
	memcpy(out, program, (size_t)n);
	return n;
}

int ov_os_hook(long nr, long *a, const char *program, long *result)
{
	if (nr == SYS_mmap) {
		if ((a[2] & PROT_EXEC_BIT) && (int)a[4] >= 0 && !(a[3] & MAP_ANONYMOUS))
			*result = ov_map_code(a);
		else
			*result = sys6(SYS_mmap, a[0], a[1], a[2], a[3], a[4], a[5]);
		return 1;
	}
	if (nr == SYS_readlink && self_link(a[0])) {
		*result = read_link((char *)a[1], a[2], program);
		return 1;
	}
	if (nr == SYS_readlinkat && self_link(a[1])) {
		*result = read_link((char *)a[2], a[3], program);
		return 1;
	}
	if (nr == SYS_execveat) {
		/* a program named by a descriptor cannot be taken over; the C
		 * library then goes the way through /proc */
		if (a[0] != AT_FDCWD || a[4] != 0) {
			*result = -ERR_NOSYS;
			return 1;
		}
		*result = ov_dispatch(SYS_execve, a + 1);
		return 1;
	}
	if ((nr == SYS_open || nr == SYS_execve || nr == SYS_stat) && self_link(a[0]))
		a[0] = (long)program;
	if ((nr == SYS_openat || nr == SYS_newfstatat) && self_link(a[1]))
		a[1] = (long)program;
	return 0;
}

/*
 * The kernel alone can give the rights of a set-id or capability program and
 * run code of another kind, the BSD's own programs among it.
 */
int ov_os_overlays(const char *path)
{
	unsigned char head[20], status[144];
	unsigned int mode;
	long fd, got;
	int can = 0;

	fd = sys3(SYS_open, (long)path, O_RDONLY, 0);
	if (fd < 0) {
		return 0;
	}
	got = sys3(SYS_read, fd, (long)head, sizeof(head));
	if (got >= 2 && head[0] == '#' && head[1] == '!') {
		can = 1;
	} else if (got == sizeof(head) && memcmp(head, "\177ELF", 4) == 0) {
		can = head[4] == 2 && (head[7] == 0 || head[7] == 3) &&
		    head[18] == 62;
	}
	if (can) {
		/* struct stat of x86_64 has st_mode at byte 24 */
		if (sys3(SYS_fstat, fd, (long)status, 0) < 0) {
			can = 0;
		} else {
			memcpy(&mode, status + 24, sizeof(mode));
			can = (mode & 06000) == 0 &&
			    sys4(SYS_fgetxattr, fd, (long)"security.capability", 0, 0) < 0;
		}
	}
	sys1(SYS_close, fd);
	return can;
}

void ov_os_self(char *out, const unsigned long *aux, char **envp)
{
	long n = sys3(SYS_readlink, (long)"/proc/self/exe", (long)out, OV_PATH - 1);

	(void)aux;
	(void)envp;
	if (n <= 0 || n >= OV_PATH - 1)
		ov_die("the kernel does not say where this program is", 0);
	out[n] = 0;
}

long ov_os_realpath(const char *path, char *out)
{
	static const char prefix[] = "/proc/self/fd/";
	char link[sizeof(prefix) + 24], digits[24];
	long fd, n, v;
	int k = 0, i = sizeof(prefix) - 1;

	fd = sys3(SYS_open, (long)path, O_PATH_CLOEXEC, 0);
	if (fd < 0)
		return fd;
	memcpy(link, prefix, sizeof(prefix) - 1);
	v = fd;
	do {
		digits[k++] = (char)('0' + v % 10);
		v /= 10;
	} while (v);
	while (k)
		link[i++] = digits[--k];
	link[i] = 0;
	n = sys3(SYS_readlink, (long)link, (long)out, OV_PATH - 1);
	sys1(SYS_close, fd);
	if (n < 0)
		return n;
	out[n] = 0;
	return 0;
}

unsigned long ov_os_execname_tag(void)
{
	return AT_EXECFN;
}

void ov_os_start(const char *program)
{
	const char *p, *name = program;

	for (p = program; *p; p++) {
		if (*p == '/')
			name = p + 1;
	}
	sys6(SYS_prctl, PR_SET_NAME, (long)name, 0, 0, 0, 0);
}
