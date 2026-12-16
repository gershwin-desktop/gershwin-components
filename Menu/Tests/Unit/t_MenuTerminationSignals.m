/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* TERM and INT while Menu starts: held from the start of main() until
   Menu's own handler is in place, then handled by it, never by whatever
   handler (or default action) was there before.  Copies of this tool get
   the signal at each step.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuTerminationSignals.h"
#include <limits.h>
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile sig_atomic_t gHandled;
static volatile sig_atomic_t gToolkit;

static void MenuHandler(int sig)
{
    gHandled = sig;
}

/* Stands in for the toolkit's handler, which must never run. */
static void ToolkitHandler(int sig)
{
    gToolkit = sig;
}

static void *Worker(void *unused)
{
    (void)unused;
    pause();
    return NULL;
}

/* In a copy: the start of Menu, with sig raised while it starts.  Exits 7
   when Menu's handler got it after release, 8 when the toolkit's did,
   9 when nothing did. */
static int Child(int sig, BOOL withThread)
{
    MenuHoldTerminationSignals();
    signal(SIGTERM, ToolkitHandler);
    signal(SIGINT, ToolkitHandler);
    if (withThread) {
        /* A thread the toolkit starts meanwhile. */
        pthread_t thread;
        pthread_create(&thread, NULL, Worker, NULL);
    }
    kill(getpid(), sig);
    usleep(200000);
    if (gToolkit != 0) {
        return 8;
    }
    signal(SIGTERM, MenuHandler);
    signal(SIGINT, MenuHandler);
    MenuReleaseTerminationSignals();
    for (int i = 0; i < 20 && gHandled == 0; i++) {
        usleep(10000);
    }
    if (gToolkit != 0) {
        return 8;
    }
    return gHandled == sig ? 7 : 9;
}

static int Run(const char *self, const char *mode)
{
    pid_t pid = fork();
    if (pid == 0) {
        execl(self, self, mode, (char *)NULL);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    return status;
}

static BOOL HandledByMenu(int status)
{
    return WIFEXITED(status) && WEXITSTATUS(status) == 7;
}

int main(int argc, char **argv)
{
    if (argc > 1) {
        int sig = strstr(argv[1], "int") != NULL ? SIGINT : SIGTERM;
        return Child(sig, strstr(argv[1], "thread") != NULL);
    }
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char self[PATH_MAX];
    if (realpath(argv[0], self) == NULL) {
        strncpy(self, argv[0], sizeof(self) - 1);
        self[sizeof(self) - 1] = '\0';
    }

    START_SET("a signal while Menu starts")
    PASS(HandledByMenu(Run(self, "term")),
         "TERM is held until Menu's handler is in place, then handled by it");
    PASS(HandledByMenu(Run(self, "int")), "and INT as well");
    PASS(HandledByMenu(Run(self, "term-thread")),
         "a thread started meanwhile does not take the signal");
    END_SET("a signal while Menu starts")

    [pool release];
    return 0;
}
