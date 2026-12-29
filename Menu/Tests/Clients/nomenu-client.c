/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A plain X11 window without a menu, for the scenario suite: the program that
 * Menu must still name and give a Quit item.
 *
 *   --class NAME           WM_CLASS class (default Nomenu); the instance
 *                          name is NAME in lower case unless --instance
 *   --instance NAME        WM_CLASS instance name
 *   --title TEXT           window title, also _NET_WM_NAME
 *   --desktop-entry        write a desktop entry (Name=, StartupWMClass=)
 *                          into the XDG data directory of this session
 *   --desktop-name TEXT    the Name= of that entry (default "Entry Name")
 *   --no-desktop-entry     write none (the default)
 *   --dialog               a second window, transient for the first
 *   --helper-windows N     N windows that are never mapped and N
 *                          override-redirect ones, as Chromium makes
 *   --exit-after S         end after S seconds (default: run until closed
 *                          or terminated)
 *   --ignore-close         a program that does not answer: a close request
 *                          (WM_DELETE_WINDOW) prints "close ignored" and
 *                          changes nothing
 *
 * Prints "window ID" (hex) for the main window and "dialog ID" and
 * "helper ID" lines, so a check can find the windows, then "ready". */

#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>

#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t gStop = 0;
static char gEntryPath[1024] = "";

static void OnSignal(int sig)
{
    (void)sig;
    gStop = 1;
}

static void RemoveEntry(void)
{
    if (gEntryPath[0] != '\0') {
        unlink(gEntryPath);
    }
}

static void MakeDirs(const char *path)
{
    char buffer[1024];
    snprintf(buffer, sizeof(buffer), "%s", path);
    for (char *p = buffer + 1; *p != '\0'; p++) {
        if (*p == '/') {
            *p = '\0';
            mkdir(buffer, 0755);
            *p = '/';
        }
    }
    mkdir(buffer, 0755);
}

static void WriteDesktopEntry(const char *class, const char *name)
{
    const char *dataHome = getenv("XDG_DATA_HOME");
    const char *home = getenv("HOME");
    char dir[900];
    if (dataHome != NULL && dataHome[0] != '\0') {
        snprintf(dir, sizeof(dir), "%s/applications", dataHome);
    } else if (home != NULL) {
        snprintf(dir, sizeof(dir), "%s/.local/share/applications", home);
    } else {
        fprintf(stderr, "nomenu-client: no HOME\n");
        return;
    }
    MakeDirs(dir);
    snprintf(gEntryPath, sizeof(gEntryPath), "%s/%s.desktop", dir, class);
    FILE *f = fopen(gEntryPath, "w");
    if (f == NULL) {
        fprintf(stderr, "nomenu-client: %s: %s\n", gEntryPath, strerror(errno));
        gEntryPath[0] = '\0';
        return;
    }
    fprintf(f, "[Desktop Entry]\nType=Application\nName=%s\nExec=nomenu-client\nStartupWMClass=%s\n",
            name, class);
    fclose(f);
    atexit(RemoveEntry);
}

static void SetTitle(Display *dpy, Window w, const char *title)
{
    XStoreName(dpy, w, title);
    Atom utf8 = XInternAtom(dpy, "UTF8_STRING", False);
    Atom netName = XInternAtom(dpy, "_NET_WM_NAME", False);
    XChangeProperty(dpy, w, netName, utf8, 8, PropModeReplace,
                    (const unsigned char *)title, (int)strlen(title));
}

static Window MakeWindow(Display *dpy, Window parent, int x, int y, unsigned width,
                         unsigned height, Bool overrideRedirect)
{
    XSetWindowAttributes attrs;
    attrs.override_redirect = overrideRedirect;
    attrs.background_pixel = WhitePixel(dpy, DefaultScreen(dpy));
    attrs.event_mask = ExposureMask | StructureNotifyMask;
    return XCreateWindow(dpy, parent, x, y, width, height, 0, CopyFromParent, InputOutput,
                         CopyFromParent, CWOverrideRedirect | CWBackPixel | CWEventMask, &attrs);
}

static void SetClass(Display *dpy, Window w, const char *instance, const char *class)
{
    XClassHint hint;
    hint.res_name = (char *)instance;
    hint.res_class = (char *)class;
    XSetClassHint(dpy, w, &hint);
}

static void SetPid(Display *dpy, Window w)
{
    unsigned long pid = (unsigned long)getpid();
    XChangeProperty(dpy, w, XInternAtom(dpy, "_NET_WM_PID", False), XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)&pid, 1);
}

int main(int argc, char **argv)
{
    const char *class = "Nomenu";
    const char *instance = NULL;
    const char *title = "Nomenu window";
    const char *desktopName = "Entry Name";
    int desktopEntry = 0;
    int dialog = 0;
    int helpers = 0;
    int exitAfter = 0;
    int ignoreClose = 0;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        int more = i + 1 < argc;
        if (strcmp(a, "--class") == 0 && more) {
            class = argv[++i];
        } else if (strcmp(a, "--instance") == 0 && more) {
            instance = argv[++i];
        } else if (strcmp(a, "--title") == 0 && more) {
            title = argv[++i];
        } else if (strcmp(a, "--desktop-name") == 0 && more) {
            desktopName = argv[++i];
        } else if (strcmp(a, "--desktop-entry") == 0) {
            desktopEntry = 1;
        } else if (strcmp(a, "--no-desktop-entry") == 0) {
            desktopEntry = 0;
        } else if (strcmp(a, "--dialog") == 0) {
            dialog = 1;
        } else if (strcmp(a, "--helper-windows") == 0 && more) {
            helpers = atoi(argv[++i]);
        } else if (strcmp(a, "--exit-after") == 0 && more) {
            exitAfter = atoi(argv[++i]);
        } else if (strcmp(a, "--ignore-close") == 0) {
            ignoreClose = 1;
        } else {
            fprintf(stderr, "nomenu-client: unknown or incomplete option %s\n", a);
            return 64;
        }
    }

    char lowered[256];
    if (instance == NULL) {
        snprintf(lowered, sizeof(lowered), "%s", class);
        for (char *p = lowered; *p != '\0'; p++) {
            if (*p >= 'A' && *p <= 'Z') {
                *p = (char)(*p - 'A' + 'a');
            }
        }
        instance = lowered;
    }

    Display *dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        fprintf(stderr, "nomenu-client: cannot open the display\n");
        return 1;
    }
    signal(SIGTERM, OnSignal);
    signal(SIGINT, OnSignal);
    if (desktopEntry) {
        WriteDesktopEntry(class, desktopName);
    }

    Window root = DefaultRootWindow(dpy);
    Window main = MakeWindow(dpy, root, 120, 160, 400, 260, False);
    SetTitle(dpy, main, title);
    SetClass(dpy, main, instance, class);
    SetPid(dpy, main);
    Atom deleteAtom = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(dpy, main, &deleteAtom, 1);
    XMapWindow(dpy, main);
    printf("window %lx\n", main);

    Window dlg = 0;
    if (dialog) {
        dlg = MakeWindow(dpy, root, 220, 240, 240, 120, False);
        SetTitle(dpy, dlg, "Nomenu dialog");
        SetClass(dpy, dlg, instance, class);
        SetPid(dpy, dlg);
        XSetTransientForHint(dpy, dlg, main);
        Atom type = XInternAtom(dpy, "_NET_WM_WINDOW_TYPE", False);
        Atom dialogType = XInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DIALOG", False);
        XChangeProperty(dpy, dlg, type, XA_ATOM, 32, PropModeReplace,
                        (unsigned char *)&dialogType, 1);
        XSetWMProtocols(dpy, dlg, &deleteAtom, 1);
        XMapWindow(dpy, dlg);
        printf("dialog %lx\n", dlg);
    }

    for (int i = 0; i < helpers; i++) {
        /* Chromium keeps windows it never maps (clipboard and input
           helpers) and override-redirect ones (popups, tooltips). */
        Window hidden = MakeWindow(dpy, root, 0, 0, 10, 10, False);
        SetClass(dpy, hidden, instance, class);
        SetPid(dpy, hidden);
        printf("helper %lx unmapped\n", hidden);
        Window popup = MakeWindow(dpy, root, 600 + 20 * i, 400, 60, 20, True);
        SetClass(dpy, popup, instance, class);
        SetPid(dpy, popup);
        XMapWindow(dpy, popup);
        printf("helper %lx override-redirect\n", popup);
    }
    XSync(dpy, False);
    printf("ready\n");
    fflush(stdout);

    time_t end = exitAfter > 0 ? time(NULL) + exitAfter : 0;
    int fd = ConnectionNumber(dpy);
    while (!gStop && (end == 0 || time(NULL) < end)) {
        while (XPending(dpy) > 0) {
            XEvent e;
            XNextEvent(dpy, &e);
            if (e.type == ClientMessage && (Atom)e.xclient.data.l[0] == deleteAtom) {
                if (ignoreClose) {
                    printf("close ignored\n");
                    fflush(stdout);
                } else if (e.xclient.window == main) {
                    gStop = 1;
                } else if (e.xclient.window == dlg) {
                    XDestroyWindow(dpy, dlg);
                    dlg = 0;
                }
            }
        }
        fd_set set;
        struct timeval tv = { 0, 200000 };
        FD_ZERO(&set);
        FD_SET(fd, &set);
        select(fd + 1, &set, NULL, NULL, &tv);
    }
    XCloseDisplay(dpy);
    return 0;
}
