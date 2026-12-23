/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * safety FOLDER LOWER
 *
 * Tries to change the lower layer LOWER of the stack FOLDER by every way
 * around the ordinary calls, and checks that memory and processes behave as
 * they do without the loader. Run it on fresh layers: LOWER holds file.txt
 * ("low\n"), hide.txt, attribute.txt (with the attribute user.test) and folders
 * named deep/d/d/... 40 deep with a file in the last one.
 */

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/fs.h>
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <unistd.h>

#define FCHMODAT2 452

static const char *g_folder, *g_lower;
static int g_failed;
static sigjmp_buf g_fault;

static void check(int passed, const char *what)
{
	printf("%s %s\n", passed ? "ok    " : "FAILED", what);
	fflush(stdout);
	g_failed += !passed;
}

static char *in(const char *folder, const char *name)
{
	char *s;

	if (asprintf(&s, "%s/%s", folder, name) < 0) {
		abort();
	}
	return s;
}

static struct stat lower_state(const char *name)
{
	/* the program itself sees layers only as they are shown; a process
	 * without the loader looks at the real one */
	struct stat st;
	int link[2];

	memset(&st, 0, sizeof(st));
	if (pipe(link) == 0) {
		pid_t child = fork();

		if (child == 0) {
			dup2(link[1], 1);
			/* started without the description, it is not on layers */
			execl("/usr/bin/stat", "stat", "-c", "%s %Y %a %h", in(g_lower, name), (char *)0);
			_exit(9);
		}
		close(link[1]);
		{
			char text[100] = "";
			long size = -1, time = 0;
			unsigned mode = 0, links = 0;

			(void)!read(link[0], text, sizeof(text) - 1);
			sscanf(text, "%ld %ld %o %u", &size, &time, &mode, &links);
			st.st_size = size;
			st.st_mtime = time;
			st.st_mode = mode;
			st.st_nlink = links;
		}
		close(link[0]);
		waitpid(child, 0, 0);
	}
	return st;
}

static void on_fault(int number)
{
	siglongjmp(g_fault, number);
}

static int faults(volatile char *where)
{
	int result = sigsetjmp(g_fault, 1);

	if (result == 0) {
		*where = 1;
	}
	return result != 0;
}

static void *thread_guard(void *unused)
{
	pthread_attr_t a;
	void *base;
	size_t size;

	(void)unused;
	pthread_getattr_np(pthread_self(), &a);
	pthread_attr_getstack(&a, &base, &size);
	return (void *)(long)faults((char *)base - 64);
}

static void memory(void)
{
	char *p = mmap(0, 1 << 20, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	void *wanted = (void *)0x200000000, *guarded = 0;
	pthread_t t;

	signal(SIGSEGV, on_fault);
	signal(SIGBUS, on_fault);
	check(faults(p + 4096), "reserved memory cannot be written");
	check(mmap(wanted, 1 << 20, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0) == wanted,
	    "memory is reserved where it was asked for");
	pthread_create(&t, 0, thread_guard, 0);
	pthread_join(t, &guarded);
	check(guarded != 0, "a thread cannot leave its stack");
}

static void by_descriptor(void)
{
	struct stat before = lower_state("file.txt"), after;
	struct timespec times[2] = { { 1000, 0 }, { 1000, 0 } };
	int fd = open(in(g_folder, "file.txt"), O_RDONLY), folder, i, w, flags = FS_NOATIME_FL;
	char name[100];
	static const char *const ways[] = { "/dev/fd/%d", "/proc/self/fd/%d", "/proc/thread-self/fd/%d", "/proc/%ld/fd/%d" };

	utimensat(fd, "", times, AT_EMPTY_PATH);
	syscall(SYS_fchownat, fd, "", getuid(), getgid(), AT_EMPTY_PATH);
	syscall(FCHMODAT2, fd, "", 0600, AT_EMPTY_PATH);
	after = lower_state("file.txt");
	check(before.st_size == 4 && after.st_mtime == before.st_mtime && after.st_mode == before.st_mode,
	    "no change by a descriptor and an empty name");
	check(ioctl(fd, FS_IOC_SETFLAGS, &flags) < 0 && errno == EROFS, "no change of the flags of a file");
	(void)!linkat(fd, "", AT_FDCWD, in(g_folder, "linked"), AT_EMPTY_PATH);
	snprintf(name, sizeof(name), "/proc/self/fd/%d", fd);
	(void)!linkat(AT_FDCWD, name, AT_FDCWD, in(g_folder, "linked2"), AT_SYMLINK_FOLLOW);
	check(lower_state("file.txt").st_nlink == 1, "no second name for a file of the layer");
	for (i = 0; i < 4; i++) {
		if (i == 3) {
			snprintf(name, sizeof(name), ways[i], (long)getpid(), fd);
		} else {
			snprintf(name, sizeof(name), ways[i], fd);
		}
		w = open(name, O_WRONLY | O_APPEND);
		if (w >= 0) {
			(void)!write(w, "changed\n", 8);
			close(w);
		}
		check(lower_state("file.txt").st_size == 4, name);
	}
	folder = open(g_folder, O_RDONLY | O_DIRECTORY);
	snprintf(name, sizeof(name), "/proc/self/fd/%d/file.txt", folder);
	w = open(name, O_WRONLY | O_APPEND);
	if (w >= 0) {
		(void)!write(w, "changed\n", 8);
		close(w);
	}
	check(lower_state("file.txt").st_size == 4, "/proc/self/fd/FOLDER/file.txt");
	w = (int)syscall(SYS_creat, in(g_folder, "file.txt"), 0644);
	if (w >= 0) {
		close(w);
	}
	check(w >= 0 && lower_state("file.txt").st_size == 4, "creat makes a file of the first layer");
}

static void names(void)
{
	struct stat st;
	char deep[500] = "", value[20] = "";
	int i, fd = open(in(g_folder, ".wh.hide.txt"), O_CREAT | O_WRONLY, 0644), child, status = 0;

	check(fd < 0 && stat(in(g_folder, "hide.txt"), &st) == 0, "no program can write a mark");
	fd = open(g_folder, O_TMPFILE | O_RDWR, 0644);
	if (fd >= 0) {
		snprintf(deep, sizeof(deep), "/proc/self/fd/%d", fd);
		check(linkat(AT_FDCWD, deep, AT_FDCWD, in(g_folder, "made"), AT_SYMLINK_FOLLOW) == 0 &&
		    stat(in(g_folder, "made"), &st) == 0, "a file without a name gets one");
	}
	check(rmdir(g_folder) < 0, "the stack itself stays");
	chmod(in(g_folder, "attribute.txt"), 0600);
	check(getxattr(in(g_folder, "attribute.txt"), "user.test", value, sizeof(value)) == 5 && !strcmp(value, "value"),
	    "attributes come along into the first layer");
	child = fork();
	if (child == 0) {
		_exit(rename(in(g_folder, "deep"), in(g_folder, "moved")) == 0 ? 0 : 1);
	}
	waitpid(child, &status, 0);
	strcpy(deep, "moved");
	for (i = 0; i < 40; i++) {
		strcat(deep, "/d");
	}
	check(status == 0 && stat(in(g_folder, strcat(deep, "/end.txt")), &st) == 0, "folders 40 deep are renamed");
}

static void *small_stack(void *unused)
{
	struct stat st;
	int i;

	(void)unused;
	for (i = 0; i < 200; i++) {
		if (stat(in(g_folder, "file.txt"), &st) < 0) {
			return (void *)1;
		}
	}
	return 0;
}

static void processes(void)
{
	char *arguments[] = { (char *)"true", 0 };
	extern char **environ;
	pthread_attr_t a;
	pthread_t t;
	void *result = 0;
	int i, status = 0, failed = 0;
	pid_t child;

	for (i = 0; i < 300 && !failed; i++) {
		failed = posix_spawn(&child, "/bin/true", 0, 0, arguments, environ) != 0 ||
			waitpid(child, &status, 0) != child || status != 0;
	}
	check(!failed, "300 programs start");
	pthread_attr_init(&a);
	pthread_attr_setstacksize(&a, 20480);
	pthread_create(&t, &a, small_stack, 0);
	pthread_join(t, &result);
	check(result == 0, "a thread with a small stack still finds files after that");
}

int main(int argc, char **argv)
{
	if (argc != 3) {
		fprintf(stderr, "usage: safety FOLDER LOWER\n");
		return 2;
	}
	g_folder = argv[1];
	g_lower = argv[2];
	by_descriptor();
	names();
	memory();
	processes();
	return g_failed != 0;
}
