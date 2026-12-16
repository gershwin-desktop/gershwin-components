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
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static pid_t MBTestXvfbStart(void)
{
    for (int attempt = 0; attempt < 50; attempt++) {
        int number = 400 + (int)((getpid() + attempt * 7) % 400);
        char socket[64];
        char lock[64];
        snprintf(socket, sizeof(socket), "/tmp/.X11-unix/X%d", number);
        snprintf(lock, sizeof(lock), "/tmp/.X%d-lock", number);
        struct stat info;
        if (stat(socket, &info) == 0 || stat(lock, &info) == 0) {
            continue;
        }
        char name[16];
        snprintf(name, sizeof(name), ":%d", number);
        pid_t pid = fork();
        if (pid == 0) {
            freopen("/dev/null", "w", stderr);
            execlp("Xvfb", "Xvfb", name, "-screen", "0", "1024x768x24", "-nolisten", "tcp",
                   (char *)NULL);
            _exit(127);
        }
        if (pid < 0) {
            return 0;
        }
        setenv("DISPLAY", name, 1);
        for (int i = 0; i < 100; i++) {
            Display *display = XOpenDisplay(name);
            if (display != NULL) {
                XCloseDisplay(display);
                return pid;
            }
            usleep(50000);
        }
        kill(pid, SIGTERM);
        waitpid(pid, NULL, 0);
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
