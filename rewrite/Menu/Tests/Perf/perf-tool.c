/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The measuring half of perf.sh (rewrite/Menu/PLAN.md, R0.7).  Times are
 * CLOCK_MONOTONIC milliseconds, the clock of the inspector's events, so a
 * time printed here and an event time of Menu can be subtracted.
 *
 *   perf-tool now
 *       the monotonic milliseconds
 *   perf-tool exec TIMEFILE PROGRAM ARGS...
 *       writes the time to TIMEFILE, then becomes PROGRAM (same pid, so
 *       the time is the start of that very process)
 *   perf-tool bar READYFILE SECONDS
 *       waits for the menu bar to be mapped (a top-level dock window with
 *       a top strut) and prints the time; creates READYFILE once it
 *       watches, so nothing is missed.  Exit 1 on timeout, 3 when a bar
 *       is mapped already
 *   perf-tool switch GAP_MS COUNT WINDOW...
 *       COUNT times: runs "xdotool windowactivate W" for the next window
 *       in turn, then waits until GAP_MS after that start; prints
 *       "TIME WINDOW" (decimal) per switch, TIME taken just before
 *       xdotool starts
 *   perf-tool sample PID SECONDS
 *       CPU ticks (utime + stime of the whole process) and voluntary and
 *       involuntary context switches (summed over its threads) during
 *       SECONDS; then the resident memory
 *   perf-tool stat PID
 *       ticks and resident memory now
 */

#include <X11/Xatom.h>
#include <X11/Xlib.h>

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

static double now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec * 1000.0 + (double)t.tv_nsec / 1.0e6;
}

static void sleep_until(double when)
{
    double left = when - now_ms();
    if (left <= 0) {
        return;
    }
    struct timespec t;
    t.tv_sec = (time_t)(left / 1000.0);
    t.tv_nsec = (long)((left - (double)t.tv_sec * 1000.0) * 1.0e6);
    while (nanosleep(&t, &t) != 0 && errno == EINTR) {
    }
}

static int usage(void)
{
    fprintf(stderr,
            "usage: perf-tool now | exec TIMEFILE PROGRAM ARGS... | bar READYFILE SECONDS\n"
            "       | switch GAP_MS COUNT WINDOW... | sample PID SECONDS | stat PID\n");
    return 64;
}

/* ---- exec ---------------------------------------------------------- */

static int cmd_exec(int argc, char **argv)
{
    if (argc < 2) {
        return usage();
    }
    FILE *f = fopen(argv[0], "w");
    if (f == NULL) {
        perror(argv[0]);
        return 2;
    }
    fprintf(f, "%.3f\n", now_ms());
    fclose(f);
    execvp(argv[1], &argv[1]);
    perror(argv[1]);
    return 127;
}

/* ---- bar ----------------------------------------------------------- */

static Atom aType, aDock, aStrutPartial, aStrut;

static int has_dock_type(Display *dpy, Window w)
{
    Atom type;
    int format;
    unsigned long n, after;
    unsigned char *data = NULL;
    int dock = 0;
    if (XGetWindowProperty(dpy, w, aType, 0, 16, False, XA_ATOM, &type, &format,
                           &n, &after, &data) == Success && data != NULL) {
        if (format == 32) {
            Atom *atoms = (Atom *)data;
            for (unsigned long i = 0; i < n; i++) {
                if (atoms[i] == aDock) {
                    dock = 1;
                }
            }
        }
        XFree(data);
    }
    return dock;
}

/* The top strut (index 2 of both strut properties). */
static long top_strut(Display *dpy, Window w)
{
    Atom props[2] = { aStrutPartial, aStrut };
    for (int p = 0; p < 2; p++) {
        Atom type;
        int format;
        unsigned long n, after;
        unsigned char *data = NULL;
        long top = 0;
        if (XGetWindowProperty(dpy, w, props[p], 0, 12, False, XA_CARDINAL, &type,
                               &format, &n, &after, &data) == Success && data != NULL) {
            if (format == 32 && n >= 3) {
                top = ((long *)data)[2];
            }
            XFree(data);
        }
        if (top > 0) {
            return top;
        }
    }
    return 0;
}

static int is_viewable(Display *dpy, Window w)
{
    XWindowAttributes a;
    if (!XGetWindowAttributes(dpy, w, &a)) {
        return 0;
    }
    return a.map_state == IsViewable;
}

/* A bar window the window manager may have put into a frame: look at the
   top-level window and its direct children. */
static int is_bar(Display *dpy, Window w)
{
    if (!is_viewable(dpy, w)) {
        return 0;
    }
    if (has_dock_type(dpy, w) && top_strut(dpy, w) > 0) {
        return 1;
    }
    Window root, parent, *children = NULL;
    unsigned int n = 0;
    int found = 0;
    if (XQueryTree(dpy, w, &root, &parent, &children, &n)) {
        for (unsigned int i = 0; i < n && !found; i++) {
            if (has_dock_type(dpy, children[i]) && top_strut(dpy, children[i]) > 0) {
                found = 1;
            }
        }
        if (children != NULL) {
            XFree(children);
        }
    }
    return found;
}

static int ignore_errors(Display *dpy, XErrorEvent *e)
{
    (void)dpy;
    (void)e;
    return 0;
}

static int cmd_bar(int argc, char **argv)
{
    if (argc != 2) {
        return usage();
    }
    Display *dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        fprintf(stderr, "perf-tool: cannot open the display\n");
        return 2;
    }
    /* Windows vanish between the event and the question about them. */
    XSetErrorHandler(ignore_errors);
    aType = XInternAtom(dpy, "_NET_WM_WINDOW_TYPE", False);
    aDock = XInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DOCK", False);
    aStrutPartial = XInternAtom(dpy, "_NET_WM_STRUT_PARTIAL", False);
    aStrut = XInternAtom(dpy, "_NET_WM_STRUT", False);
    Window root = DefaultRootWindow(dpy);
    XSelectInput(dpy, root, SubstructureNotifyMask);
    XSync(dpy, False);

    Window r, p, *children = NULL;
    unsigned int n = 0;
    int already = 0;
    if (XQueryTree(dpy, root, &r, &p, &children, &n)) {
        for (unsigned int i = 0; i < n; i++) {
            if (is_bar(dpy, children[i])) {
                already = 1;
            }
            /* The strut may come after the map. */
            XSelectInput(dpy, children[i], PropertyChangeMask | SubstructureNotifyMask);
        }
        if (children != NULL) {
            XFree(children);
        }
    }
    if (already) {
        fprintf(stderr, "perf-tool: a bar is mapped already\n");
        return 3;
    }
    XSync(dpy, False);
    int fd = open(argv[0], O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        perror(argv[0]);
        return 2;
    }
    close(fd);

    double deadline = now_ms() + atof(argv[1]) * 1000.0;
    int xfd = ConnectionNumber(dpy);
    while (now_ms() < deadline) {
        while (XPending(dpy)) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            Window check = None;
            if (ev.type == CreateNotify && ev.xcreatewindow.parent == root) {
                XSelectInput(dpy, ev.xcreatewindow.window,
                             PropertyChangeMask | SubstructureNotifyMask);
            } else if (ev.type == MapNotify) {
                check = ev.xmap.window;
            } else if (ev.type == PropertyNotify) {
                check = ev.xproperty.window;
            }
            if (check != None && is_bar(dpy, check)) {
                printf("%.3f\n", now_ms());
                fflush(stdout);
                XCloseDisplay(dpy);
                return 0;
            }
        }
        fd_set set;
        FD_ZERO(&set);
        FD_SET(xfd, &set);
        struct timeval tv = { 0, 100000 };
        select(xfd + 1, &set, NULL, NULL, &tv);
    }
    XCloseDisplay(dpy);
    return 1;
}

/* ---- switch -------------------------------------------------------- */

static int cmd_switch(int argc, char **argv)
{
    if (argc < 3) {
        return usage();
    }
    double gap = atof(argv[0]);
    long count = atol(argv[1]);
    int nwin = argc - 2;
    unsigned long *wins = calloc((size_t)nwin, sizeof(unsigned long));
    char **names = calloc((size_t)nwin, sizeof(char *));
    if (wins == NULL || names == NULL) {
        return 2;
    }
    for (int i = 0; i < nwin; i++) {
        wins[i] = strtoul(argv[i + 2], NULL, 0);
        names[i] = malloc(32);
        if (names[i] == NULL) {
            return 2;
        }
        snprintf(names[i], 32, "%lu", wins[i]);
    }
    for (long i = 0; i < count; i++) {
        int k = (int)(i % nwin);
        char *args[] = { "xdotool", "windowactivate", names[k], NULL };
        double start = now_ms();
        pid_t pid;
        if (posix_spawnp(&pid, "xdotool", NULL, NULL, args, environ) != 0) {
            perror("xdotool");
            return 2;
        }
        int status;
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
        }
        printf("%.3f %lu\n", start, wins[k]);
        fflush(stdout);
        sleep_until(start + gap);
    }
    return 0;
}

/* ---- sample, stat -------------------------------------------------- */

/* utime + stime of the process (dead threads included), from the fields
   after the command name, which may hold spaces. */
static long proc_ticks(int pid)
{
    char path[64], buf[1024];
    snprintf(path, sizeof path, "/proc/%d/stat", pid);
    FILE *f = fopen(path, "r");
    if (f == NULL) {
        return -1;
    }
    size_t len = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[len] = '\0';
    char *s = strrchr(buf, ')');
    if (s == NULL) {
        return -1;
    }
    /* Field 3 (state) follows; utime and stime are fields 14 and 15. */
    long utime = 0, stime = 0;
    int field = 2;
    for (char *tok = strtok(s + 1, " "); tok != NULL; tok = strtok(NULL, " ")) {
        field++;
        if (field == 14) {
            utime = atol(tok);
        } else if (field == 15) {
            stime = atol(tok);
            break;
        }
    }
    return utime + stime;
}

static long status_value(const char *path, const char *key)
{
    FILE *f = fopen(path, "r");
    if (f == NULL) {
        return -1;
    }
    char line[256];
    size_t klen = strlen(key);
    long value = -1;
    while (fgets(line, sizeof line, f) != NULL) {
        if (strncmp(line, key, klen) == 0 && line[klen] == ':') {
            value = atol(line + klen + 1);
            break;
        }
    }
    fclose(f);
    return value;
}

static long proc_rss_kb(int pid)
{
    char path[64];
    snprintf(path, sizeof path, "/proc/%d/status", pid);
    return status_value(path, "VmRSS");
}

#define MAX_TASKS 512

struct task_counts {
    int n;
    long tid[MAX_TASKS];
    long vol[MAX_TASKS];
    long invol[MAX_TASKS];
};

/* The context switches of every thread now (the kernel keeps them per
   thread, and /proc/PID/status alone is the main thread). */
static int read_tasks(int pid, struct task_counts *c)
{
    char dir[64];
    snprintf(dir, sizeof dir, "/proc/%d/task", pid);
    DIR *d = opendir(dir);
    if (d == NULL) {
        return -1;
    }
    c->n = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL && c->n < MAX_TASKS) {
        if (e->d_name[0] < '0' || e->d_name[0] > '9') {
            continue;
        }
        char path[300];
        snprintf(path, sizeof path, "%s/%s/status", dir, e->d_name);
        long v = status_value(path, "voluntary_ctxt_switches");
        long nv = status_value(path, "nonvoluntary_ctxt_switches");
        if (v < 0 || nv < 0) {
            continue;
        }
        c->tid[c->n] = atol(e->d_name);
        c->vol[c->n] = v;
        c->invol[c->n] = nv;
        c->n++;
    }
    closedir(d);
    return 0;
}

static int cmd_sample(int argc, char **argv)
{
    if (argc != 2) {
        return usage();
    }
    int pid = atoi(argv[0]);
    static struct task_counts before, after;
    long t0 = proc_ticks(pid);
    double start = now_ms();
    if (t0 < 0 || read_tasks(pid, &before) != 0) {
        fprintf(stderr, "perf-tool: no process %d\n", pid);
        return 2;
    }
    sleep_until(start + atof(argv[1]) * 1000.0);
    long t1 = proc_ticks(pid);
    if (t1 < 0 || read_tasks(pid, &after) != 0) {
        fprintf(stderr, "perf-tool: process %d ended\n", pid);
        return 2;
    }
    /* A thread that ended in between takes its count with it: counted as
       lost, so a reader knows the wakeups are a lower bound then. */
    long vol = 0, invol = 0;
    int lost = 0, born = 0;
    for (int i = 0; i < after.n; i++) {
        int found = 0;
        for (int j = 0; j < before.n; j++) {
            if (before.tid[j] == after.tid[i]) {
                vol += after.vol[i] - before.vol[j];
                invol += after.invol[i] - before.invol[j];
                found = 1;
                break;
            }
        }
        if (!found) {
            vol += after.vol[i];
            invol += after.invol[i];
            born++;
        }
    }
    for (int j = 0; j < before.n; j++) {
        int found = 0;
        for (int i = 0; i < after.n; i++) {
            if (before.tid[j] == after.tid[i]) {
                found = 1;
                break;
            }
        }
        if (!found) {
            lost++;
        }
    }
    printf("ticks %ld\nwakeups %ld\ninvoluntary %ld\nthreads %d\nthreads_born %d\n"
           "threads_lost %d\nrss_kb %ld\nticks_per_second %ld\n",
           t1 - t0, vol, invol, after.n, born, lost, proc_rss_kb(pid),
           sysconf(_SC_CLK_TCK));
    return 0;
}

static int cmd_stat(int argc, char **argv)
{
    if (argc != 1) {
        return usage();
    }
    int pid = atoi(argv[0]);
    long ticks = proc_ticks(pid);
    if (ticks < 0) {
        fprintf(stderr, "perf-tool: no process %d\n", pid);
        return 2;
    }
    printf("ticks %ld\nrss_kb %ld\n", ticks, proc_rss_kb(pid));
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        return usage();
    }
    const char *cmd = argv[1];
    if (strcmp(cmd, "now") == 0) {
        printf("%.3f\n", now_ms());
        return 0;
    }
    if (strcmp(cmd, "exec") == 0) {
        return cmd_exec(argc - 2, argv + 2);
    }
    if (strcmp(cmd, "bar") == 0) {
        return cmd_bar(argc - 2, argv + 2);
    }
    if (strcmp(cmd, "switch") == 0) {
        return cmd_switch(argc - 2, argv + 2);
    }
    if (strcmp(cmd, "sample") == 0) {
        return cmd_sample(argc - 2, argv + 2);
    }
    if (strcmp(cmd, "stat") == 0) {
        return cmd_stat(argc - 2, argv + 2);
    }
    return usage();
}
