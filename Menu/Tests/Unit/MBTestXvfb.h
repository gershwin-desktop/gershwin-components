/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A private Xvfb for the live tests, started by the test itself so it never
 * touches a display someone works on.  MBTestXvfbStart sets DISPLAY and
 * returns the server's pid (0 when no server came up); MBTestXvfbStop ends
 * it. */

#ifndef MB_TEST_XVFB_H
#define MB_TEST_XVFB_H

#include <X11/Xlib.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static pid_t MBTestXvfbStartOnce(void)
{
    /* Xvfb picks a free display itself and writes its number to the pipe
       (-displayfd): choosing a number here and starting the server after
       races with any other test or session starting one at the same
       moment, and then the test talks to a server that is not its own. */
    int fds[2];
    if (pipe(fds) != 0) {
        return 0;
    }
    pid_t pid = fork();
    if (pid == 0) {
        close(fds[0]);
        freopen("/dev/null", "w", stderr);
        char fd[16];
        snprintf(fd, sizeof(fd), "%d", fds[1]);
        execlp("Xvfb", "Xvfb", "-displayfd", fd, "-screen", "0", "1024x768x24",
               "-nolisten", "tcp", (char *)NULL);
        _exit(127);
    }
    close(fds[1]);
    if (pid < 0) {
        close(fds[0]);
        return 0;
    }
    char number[32];
    size_t used = 0;
    ssize_t got;
    while (used < sizeof(number) - 1
           && (got = read(fds[0], number + used, sizeof(number) - 1 - used)) > 0) {
        used += (size_t)got;
        if (memchr(number, '\n', used) != NULL) {
            break;
        }
    }
    close(fds[0]);
    number[used] = '\0';
    /* Display 0 is a real answer: Xvfb takes the lowest free number. */
    char *end = NULL;
    long display = strtol(number, &end, 10);
    if (used == 0 || end == number || display < 0) {
        kill(pid, SIGTERM);
        waitpid(pid, NULL, 0);
        return 0;
    }
    char name[16];
    snprintf(name, sizeof(name), ":%ld", display);
    setenv("DISPLAY", name, 1);
    return pid;
}

/* Several servers starting at the same moment can still collide on a
   display inside Xvfb, which then gives up; another attempt finds a free
   one. */
static pid_t MBTestXvfbStart(void)
{
    for (int attempt = 0; attempt < 5; attempt++) {
        pid_t pid = MBTestXvfbStartOnce();
        if (pid > 0) {
            return pid;
        }
        usleep(200000 * (useconds_t)(attempt + 1));
    }
    return 0;
}

static void MBTestXvfbStop(pid_t pid)
{
    if (pid > 0) {
        kill(pid, SIGTERM);
        waitpid(pid, NULL, 0);
    }
}

#endif
