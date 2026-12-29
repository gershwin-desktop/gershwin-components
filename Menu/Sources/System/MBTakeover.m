/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBTakeover.h"
#include <X11/Xatom.h>
#include <limits.h>
#include <signal.h>
#include <stdlib.h>
#include <unistd.h>
#if defined(__FreeBSD__) || defined(__NetBSD__)
#include <sys/param.h>
#include <sys/sysctl.h>
#endif

/* The connection MBTakeOverDisplay owns the selection with until the X
   thread runs, and the X thread's owner window after that. */
static Display *gEarlyDisplay;
static Window gEarlyOwner;
static Window gOwner;

NSString *MBTakeoverPathFromLink(NSString *link)
{
    return [link hasSuffix:@" (deleted)"] ? [link substringToIndex:[link length] - 10] : link;
}

NSString *MBTakeoverExecutableOfProcess(pid_t pid)
{
    NSString *path = nil;
#if defined(__FreeBSD__) || defined(__NetBSD__)
    /* FreeBSD mounts no procfs by default; the kernel names the file. */
#if defined(__NetBSD__)
    int mib[4] = { CTL_KERN, KERN_PROC_ARGS, (int)pid, KERN_PROC_PATHNAME };
#else
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, (int)pid };
#endif
    char buffer[PATH_MAX];
    size_t length = sizeof(buffer);
    if (sysctl(mib, 4, buffer, &length, NULL, 0) == 0 && length > 1) {
        path = [NSString stringWithUTF8String:buffer];
    }
#endif
    /* Linux's procfs calls the link exe, the BSDs' file. */
    NSFileManager *files = [NSFileManager defaultManager];
    for (NSString *link in @[ @"exe", @"file" ]) {
        if (path == nil) {
            path = [files pathContentOfSymbolicLinkAtPath:
                              [NSString stringWithFormat:@"/proc/%d/%@", (int)pid, link]];
        }
    }
    path = MBTakeoverPathFromLink(path);
    char resolved[PATH_MAX];
    if (path != nil && realpath([path fileSystemRepresentation], resolved) != NULL) {
        return [NSString stringWithUTF8String:resolved];
    }
    return path;
}

/* Whether path is Menu.app/Menu, wherever it was built or installed. */
static BOOL MBIsMenu(NSString *path)
{
    NSString *bundle = [[path stringByDeletingLastPathComponent] lastPathComponent];
    return [[path lastPathComponent] isEqualToString:@"Menu"] && [bundle isEqualToString:@"Menu.app"];
}

BOOL MBTakeoverSameProgram(NSString *path, NSString *other)
{
    if (path == nil || other == nil) {
        return NO;
    }
    return [path isEqualToString:other]
        || (MBIsMenu(path) && MBIsMenu(other));
}

pid_t MBTakeoverVictim(pid_t ownerPID, pid_t ownPID, NSString *ownExecutable,
                       NSString *(^executableOf)(pid_t pid))
{
    if (ownerPID <= 0 || ownerPID == ownPID) {
        return 0;
    }
    return MBTakeoverSameProgram(executableOf(ownerPID), ownExecutable) ? ownerPID : 0;
}

static Atom MBSelection(Display *display)
{
    char name[32];
    snprintf(name, sizeof(name), "_MENU_S%d", DefaultScreen(display));
    return XInternAtom(display, name, False);
}

static pid_t MBWindowPID(Display *display, Window window)
{
    Atom type = None;
    int format = 0;
    unsigned long count = 0, after = 0;
    unsigned char *data = NULL;
    pid_t pid = 0;
    if (XGetWindowProperty(display, window, XInternAtom(display, "_NET_WM_PID", False), 0, 1,
                           False, XA_CARDINAL, &type, &format, &count, &after, &data) == Success
        && type == XA_CARDINAL && format == 32 && count == 1) {
        pid = (pid_t)*(unsigned long *)(void *)data;
    }
    if (data != NULL) {
        XFree(data);
    }
    return pid;
}

/* Waits in 0.1 s steps, at most seconds, until pid no longer runs this
   program: ended, a zombie (procfs names no file for it) or reused. */
static BOOL MBWaitGone(pid_t pid, NSString *program, double seconds)
{
    for (int step = 0; step < (int)(seconds * 10); step++) {
        if (kill(pid, 0) != 0
            || !MBTakeoverSameProgram(MBTakeoverExecutableOfProcess(pid), program)) {
            return YES;
        }
        usleep(100000);
    }
    return NO;
}

static Window MBOwnSelection(Display *display, Atom selection)
{
    Window window = XCreateSimpleWindow(display, DefaultRootWindow(display), -1, -1, 1, 1,
                                        0, 0, 0);
    unsigned long pid = (unsigned long)getpid();
    XChangeProperty(display, window, XInternAtom(display, "_NET_WM_PID", False), XA_CARDINAL,
                    32, PropModeReplace, (unsigned char *)&pid, 1);
    XSetSelectionOwner(display, selection, window, CurrentTime);
    return window;
}

BOOL MBTakeOverDisplay(void)
{
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        NSLog(@"Menu: cannot open the display %s", getenv("DISPLAY") ?: "(DISPLAY unset)");
        return NO;
    }
    Atom selection = MBSelection(display);
    Window owner = XGetSelectionOwner(display, selection);
    NSString *program = MBTakeoverExecutableOfProcess(getpid());
    pid_t victim = owner == None ? 0 : MBTakeoverVictim(MBWindowPID(display, owner), getpid(),
                                                         program, ^NSString *(pid_t pid) {
        return MBTakeoverExecutableOfProcess(pid);
    });
    if (victim > 0) {
        NSLog(@"Menu: ending the Menu of this display (pid %d)", (int)victim);
        kill(victim, SIGTERM);
        if (!MBWaitGone(victim, program, 5.0)) {
            NSLog(@"Menu: pid %d did not end within 5 s; killing it", (int)victim);
            kill(victim, SIGKILL);
            MBWaitGone(victim, program, 1.0);
        }
    }
    gEarlyDisplay = display;
    gEarlyOwner = MBOwnSelection(display, selection);
    XSync(display, False);
    return YES;
}

BOOL MBTakeoverMoveTo(Display *display)
{
    Atom selection = MBSelection(display);
    if (gEarlyDisplay != NULL && XGetSelectionOwner(display, selection) != gEarlyOwner) {
        return NO;
    }
    gOwner = MBOwnSelection(display, selection);
    XSync(display, False);
    if (gEarlyDisplay != NULL) {
        XCloseDisplay(gEarlyDisplay);
        gEarlyDisplay = NULL;
    }
    return XGetSelectionOwner(display, selection) == gOwner;
}

BOOL MBTakeoverLost(const XEvent *event)
{
    return event->type == SelectionClear && gOwner != None
        && event->xselectionclear.window == gOwner;
}
