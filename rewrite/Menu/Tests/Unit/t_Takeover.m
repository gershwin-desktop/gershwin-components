/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* One Menu per display (Q428): which process a starting Menu ends (the
   cases of the old Menu's t_MenuInstanceTakeover, and Menu and MenuNext
   as one program), and the takeover itself on a private Xvfb, with copies
   of this tool standing in for Menus: the newer one ends the older, one
   that loses the selection to a Menu that ends nobody quits, one that
   ignores TERM is killed, and a process of another program is never
   signalled. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBTakeover.h"
#import "MBTestXvfb.h"
#include <X11/Xatom.h>
#include <errno.h>
#include <limits.h>
#include <poll.h>
#include <time.h>

static NSString *const Installed = @"/System/Library/CoreServices/Applications/Menu.app/Menu";
static NSString *const Next = @"/System/Library/CoreServices/Applications/MenuNext.app/MenuNext";

/* A stand-in Menu: takes over the display, moves the selection to a
   second connection as the X thread does, and runs until it loses the
   selection (exit 42) or a signal ends it.  "stubborn" ignores TERM. */
static int Child(const char *mode)
{
    if (strcmp(mode, "stubborn") == 0) {
        signal(SIGTERM, SIG_IGN);
    }
    if (!MBTakeOverDisplay()) {
        return 2;
    }
    Display *display = XOpenDisplay(NULL);
    if (display == NULL || !MBTakeoverMoveTo(display)) {
        return 3;
    }
    for (;;) {
        XEvent event;
        XNextEvent(display, &event);
        if (MBTakeoverLost(&event)) {
            return 42;
        }
    }
}

static pid_t Start(const char *self, const char *mode)
{
    pid_t pid = fork();
    if (pid == 0) {
        execl(self, self, mode, (char *)NULL);
        _exit(127);
    }
    return pid;
}

static Atom Selection(Display *display)
{
    return XInternAtom(display, "_MENU_S0", False);
}

static pid_t OwnerPID(Display *display)
{
    Window owner = XGetSelectionOwner(display, Selection(display));
    if (owner == None) {
        return 0;
    }
    Atom type;
    int format;
    unsigned long count, after;
    unsigned char *data = NULL;
    pid_t pid = 0;
    if (XGetWindowProperty(display, owner, XInternAtom(display, "_NET_WM_PID", False), 0, 1,
                           False, XA_CARDINAL, &type, &format, &count, &after, &data) == Success
        && count == 1) {
        pid = (pid_t)*(unsigned long *)(void *)data;
    }
    if (data != NULL) {
        XFree(data);
    }
    return pid;
}

/* Waits up to seconds for the selection to name pid. */
static BOOL WaitOwner(Display *display, pid_t pid, double seconds)
{
    for (int i = 0; i < (int)(seconds * 20); i++) {
        if (OwnerPID(display) == pid) {
            return YES;
        }
        usleep(50000);
    }
    return NO;
}

/* Waits up to seconds for pid to end; its status, or -1. */
static int WaitEnd(pid_t pid, double seconds)
{
    for (int i = 0; i < (int)(seconds * 20); i++) {
        int status;
        if (waitpid(pid, &status, WNOHANG) == pid) {
            return status;
        }
        usleep(50000);
    }
    return -1;
}

static double Now(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec / 1e9;
}

int main(int argc, char **argv)
{
    if (argc > 1) {
        @autoreleasepool {
            return Child(argv[1]);
        }
    }
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("which process a starting Menu ends")
    NSDictionary *processes = @{ @100: Installed, @300: Installed, @400: @"/usr/bin/xterm",
                                 @600: Next };
    NSString *(^executable)(pid_t) = ^NSString *(pid_t pid) {
        return processes[@(pid)];
    };
    PASS(MBTakeoverVictim(300, 200, Installed, executable) == 300,
         "the Menu that owned the selection on this display is ended");
    PASS(MBTakeoverVictim(0, 200, Installed, executable) == 0,
         "no owner on this display: a Menu of another display is left alone");
    PASS(MBTakeoverVictim(200, 200, Installed, executable) == 0, "never itself");
    PASS(MBTakeoverVictim(400, 200, Installed, executable) == 0,
         "a process of another program is never signalled");
    PASS(MBTakeoverVictim(500, 200, Installed, executable) == 0,
         "a process that is gone or cannot be read is not signalled");
    PASS(MBTakeoverVictim(300, 200, nil, executable) == 0,
         "without its own executable nothing matches");
    PASS(MBTakeoverVictim(600, 200, Installed, executable) == 600,
         "the old Menu ends MenuNext");
    PASS(MBTakeoverVictim(300, 200, Next, executable) == 300, "MenuNext ends the old Menu");
    END_SET("which process a starting Menu ends")

    START_SET("the same program")
    PASS(MBTakeoverSameProgram(Installed, Installed), "the same file");
    PASS(MBTakeoverSameProgram(Next, Installed) && MBTakeoverSameProgram(Installed, Next),
         "Menu and MenuNext, both ways");
    PASS(MBTakeoverSameProgram(@"/tmp/wa/rewrite/Menu/MenuNext.app/MenuNext", Installed),
         "a MenuNext built elsewhere and the installed Menu");
    PASS(!MBTakeoverSameProgram(@"/usr/bin/Menu", Installed),
         "a Menu outside its bundle is another program");
    PASS(!MBTakeoverSameProgram(@"/x/Menu.app/MenuNext", Installed),
         "an executable in the other bundle's name is another program");
    PASS(!MBTakeoverSameProgram(@"/usr/bin/xterm", Installed), "xterm is not Menu");
    PASS(!MBTakeoverSameProgram(nil, Installed) && !MBTakeoverSameProgram(Installed, nil),
         "an unknown executable matches nothing");
    PASS(MBTakeoverSameProgram(@"/usr/bin/xterm", @"/usr/bin/xterm"),
         "any program is itself");
    END_SET("the same program")

    START_SET("executables")
    PASS([MBTakeoverPathFromLink(@"/System/Menu.app/Menu (deleted)")
          isEqualToString:@"/System/Menu.app/Menu"],
         "a replaced binary still names its program");
    PASS([MBTakeoverPathFromLink(@"/System/Menu.app/Menu") isEqualToString:@"/System/Menu.app/Menu"],
         "a current binary is named as it is");
    PASS(MBTakeoverPathFromLink(nil) == nil, "no link, no program");
    NSString *mine = MBTakeoverExecutableOfProcess(getpid());
    PASS([[mine lastPathComponent] isEqualToString:@"t_Takeover"],
         "the executable of a live process is found");
    PASS(MBTakeoverExecutableOfProcess(INT_MAX - 1) == nil, "a pid that does not exist has none");
    END_SET("executables")

    pid_t server = MBTestXvfbStart();
    if (server == 0) {
        printf("SKIP: no Xvfb, the takeover on a display is not tested\n");
        [pool release];
        return 0;
    }
    Display *display = XOpenDisplay(NULL);
    char self[PATH_MAX];
    if (realpath(argv[0], self) == NULL) {
        strcpy(self, argv[0]);
    }

    START_SET("the takeover on a display")
    pid_t first = Start(self, "plain");
    PASS(WaitOwner(display, first, 5), "the first Menu owns the selection");

    pid_t second = Start(self, "plain");
    PASS(WaitOwner(display, second, 7), "a second Menu takes the selection");
    int status = WaitEnd(first, 2);
    PASS(status != -1 && WIFSIGNALED(status) && WTERMSIG(status) == SIGTERM,
         "and has ended the first with TERM");

    /* A Menu that ends nobody (the old Menu with MenuNext before it
       knows MenuNext) takes the selection: the one that had it quits. */
    Window foreign = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 1, 1, 0, 0, 0);
    XSetSelectionOwner(display, Selection(display), foreign, CurrentTime);
    XSync(display, False);
    status = WaitEnd(second, 3);
    PASS(status != -1 && WIFEXITED(status) && WEXITSTATUS(status) == 42,
         "a Menu that loses the selection to another quits");

    /* The owner window names a process of another program. */
    pid_t other = fork();
    if (other == 0) {
        execlp("sleep", "sleep", "30", (char *)NULL);
        _exit(127);
    }
    usleep(200000);
    unsigned long otherPID = (unsigned long)other;
    XChangeProperty(display, foreign, XInternAtom(display, "_NET_WM_PID", False), XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)&otherPID, 1);
    XSync(display, False);
    pid_t third = Start(self, "stubborn");
    PASS(WaitOwner(display, third, 5), "a Menu starts over a selection of another program");
    PASS(kill(other, 0) == 0 && WaitEnd(other, 0.1) == -1,
         "and leaves that program running");
    kill(other, SIGKILL);
    waitpid(other, NULL, 0);

    double start = Now();
    pid_t fourth = Start(self, "plain");
    status = WaitEnd(third, 8);
    double took = Now() - start;
    PASS(status != -1 && WIFSIGNALED(status) && WTERMSIG(status) == SIGKILL,
         "a Menu that ignores TERM is killed");
    PASS(took > 4.5 && took < 7.5, "after about 5 s (%.1f s)", took);
    PASS(WaitOwner(display, fourth, 3), "and the new Menu owns the selection");
    kill(fourth, SIGTERM);
    WaitEnd(fourth, 3);
    END_SET("the takeover on a display")

    XCloseDisplay(display);
    MBTestXvfbStop(server);
    [pool release];
    return 0;
}
