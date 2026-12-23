/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * threads FOLDER SECONDS
 *
 * Lists a folder of a stack in some threads while others start processes that
 * list it too, and signals come in at any time whose handlers use files. Wine
 * does all of this. Ends with an error when anything stops or a listing is not
 * complete.
 */

#include <dirent.h>
#include <err.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static const char *g_folder;
static int g_names;
static volatile int g_end;
static volatile long g_lists, g_forks, g_signals;
static pthread_t g_lister[3];

static int count(void)
{
	DIR *d = opendir(g_folder);
	int n = 0;

	if (!d) {
		return -1;
	}
	while (readdir(d)) {
		n++;
	}
	closedir(d);
	return n;
}

static void *list(void *unused)
{
	(void)unused;
	while (!g_end) {
		int n = count();

		if (n != g_names) {
			errx(1, "%d names instead of %d", n, g_names);
		}
		__sync_add_and_fetch(&g_lists, 1);
	}
	return 0;
}

static void on_signal(int number)
{
	char buffer[4096];
	int fd = open(g_folder, O_RDONLY | O_DIRECTORY);

	(void)number;
	if (fd >= 0) {
		(void)!read(fd, buffer, 0);
		close(fd);
	}
	__sync_add_and_fetch(&g_signals, 1);
}

static void *interrupt(void *unused)
{
	struct timespec pause = { 0, 200000 };
	int i;

	(void)unused;
	while (!g_end) {
		for (i = 0; i < 3; i++) {
			pthread_kill(g_lister[i], SIGUSR1);
		}
		nanosleep(&pause, 0);
	}
	return 0;
}

/* A program started with vfork closes what it does not need while it still
 * shares our memory; a listing of ours has to go on where it was. */
static void spawn_while_listing(void)
{
	posix_spawn_file_actions_t actions;
	char *arguments[] = { (char *)"true", 0 };
	DIR *d = opendir(g_folder);
	pid_t child;
	int n = 1, status, error;

	if (!d || !readdir(d)) {
		err(1, "%s", g_folder);
	}
	posix_spawn_file_actions_init(&actions);
	posix_spawn_file_actions_addclose(&actions, dirfd(d));
	error = posix_spawn(&child, "/bin/true", &actions, 0, arguments, 0);
	if (error != 0 || waitpid(child, &status, 0) != child || status != 0) {
		errx(1, "cannot start a program");
	}
	while (readdir(d)) {
		n++;
	}
	closedir(d);
	if (n != g_names) {
		errx(1, "%d names instead of %d after starting a program", n, g_names);
	}
}

int main(int argc, char **argv)
{
	time_t end;
	pthread_t interrupter;
	struct sigaction action;
	int i;

	if (argc != 3) {
		errx(2, "usage: threads FOLDER SECONDS");
	}
	g_folder = argv[1];
	g_names = count();
	if (g_names < 3) {
		errx(1, "the folder is empty");
	}
	spawn_while_listing();
	memset(&action, 0, sizeof(action));
	action.sa_handler = on_signal;
	action.sa_flags = SA_RESTART;
	sigaction(SIGUSR1, &action, 0);
	end = time(0) + atoi(argv[2]);
	for (i = 0; i < 3; i++) {
		pthread_create(&g_lister[i], 0, list, 0);
	}
	pthread_create(&interrupter, 0, interrupt, 0);
	while (time(0) < end) {
		int status = 0, waited;
		pid_t child = fork();

		if (child < 0) {
			err(1, "fork");
		}
		if (child == 0) {
			/* only calls that are allowed here; opendir happens to work */
			_exit(count() == g_names ? 0 : 3);
		}
		for (waited = 0; waitpid(child, &status, WNOHANG) == 0; waited++) {
			if (waited > 5000) {
				kill(child, SIGKILL);
				errx(1, "a new process stopped after %ld", g_forks);
			}
			usleep(1000);
		}
		if (status != 0) {
			errx(1, "a new process ended with %x", status);
		}
		g_forks++;
	}
	g_end = 1;
	alarm(5);
	pthread_join(interrupter, 0);
	for (i = 0; i < 3; i++) {
		pthread_join(g_lister[i], 0);
	}
	printf("%ld listings, %ld processes, %ld signals\n", g_lists, g_forks, g_signals);
	return 0;
}
