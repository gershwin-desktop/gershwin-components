/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The added menu's Quit (Q281, Q282, Q284): the windows of the program
   its token names are asked to close with WM_DELETE_WINDOW, not its
   dialogs, not windows that cannot take the request, not another
   process's or another computer's, whatever window is active when the key
   is pressed; nothing is killed.  Stand-in windows on a private Xvfb, no
   window manager: the test keeps _NET_CLIENT_LIST itself and reads the
   requests its windows get. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#import "MBQuitAction.h"
#import "MBXFocus.h"
#import "MBXErrorTrap.h"
#import "MBTestXvfb.h"

static Display *display;

/* A stand-in program window: class, pid, maybe deletable, maybe a dialog
   of owner, maybe of another computer. */
static Window MakeWindow(const char *class, long pid, BOOL deletable, Window owner,
                         const char *machine)
{
    Window window = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 50, 50, 0, 0, 0);
    XClassHint hint = { (char *)"standin", (char *)class };
    XSetClassHint(display, window, &hint);
    if (pid > 0) {
        XChangeProperty(display, window, XInternAtom(display, "_NET_WM_PID", False), XA_CARDINAL,
                        32, PropModeReplace, (unsigned char *)&pid, 1);
    }
    if (deletable) {
        Atom deleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", False);
        XSetWMProtocols(display, window, &deleteWindow, 1);
    }
    if (owner != 0) {
        XSetTransientForHint(display, window, owner);
    }
    if (machine != NULL) {
        XTextProperty text;
        char *name = (char *)machine;
        if (XStringListToTextProperty(&name, 1, &text) != 0) {
            XSetWMClientMachine(display, window, &text);
            XFree(text.value);
        }
    }
    return window;
}

static void SetWindowList(const char *property, Window *windows, int count)
{
    long values[16];
    for (int i = 0; i < count && i < 16; i++) {
        values[i] = (long)windows[i];
    }
    XChangeProperty(display, DefaultRootWindow(display), XInternAtom(display, property, False),
                    XA_WINDOW, 32, PropModeReplace, (unsigned char *)values, count);
    XSync(display, False);
}

/* The windows that got WM_DELETE_WINDOW since the last call, sorted. */
static NSArray *DeleteRequests(void)
{
    XSync(display, False);
    Atom protocols = XInternAtom(display, "WM_PROTOCOLS", False);
    Atom deleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", False);
    NSMutableArray *windows = [NSMutableArray array];
    while (XPending(display) > 0) {
        XEvent event;
        XNextEvent(display, &event);
        if (event.type == ClientMessage && event.xclient.message_type == protocols
            && (Atom)event.xclient.data.l[0] == deleteWindow) {
            [windows addObject:@((unsigned long)event.xclient.window)];
        }
    }
    return [windows sortedArrayUsingSelector:@selector(compare:)];
}

static NSArray *Sorted(NSArray *windows)
{
    return [windows sortedArrayUsingSelector:@selector(compare:)];
}

int main(void)
{
    pid_t server = MBTestXvfbStart();
    if (server == 0) {
        printf("SKIP: no Xvfb\n");
        return 0;
    }
    @autoreleasepool {
        display = XOpenDisplay(NULL);
        /* Menu's X thread has a connection of its own, whose errors on
           windows that went are kept for it. */
        Display *menu = XOpenDisplay(NULL);
        MBXErrorTrapInstall(menu);

        Window main = MakeWindow("Editor", 4242, YES, 0, NULL);
        Window second = MakeWindow("Editor", 4242, YES, 0, NULL);
        Window dialog = MakeWindow("Editor", 4242, YES, main, NULL);
        Window fixed = MakeWindow("Editor", 4242, NO, 0, NULL);
        Window remote = MakeWindow("Editor", 4242, YES, 0, "elsewhere.example");
        Window other = MakeWindow("Viewer", 4343, YES, 0, NULL);
        Window legacy1 = MakeWindow("Legacy", 0, YES, 0, NULL);
        Window legacy2 = MakeWindow("Legacy", 0, YES, 0, NULL);
        Window all[] = { main, second, dialog, fixed, remote, other, legacy1, legacy2 };
        SetWindowList("_NET_CLIENT_LIST", all, 8);
        Window none = 0;
        SetWindowList("_NET_ACTIVE_WINDOW", &main, 1);
        NSDictionary *armed = MBXWindowRecord(menu, main);
        NSArray *expected = Sorted(@[ @((unsigned long)main), @((unsigned long)second) ]);

        START_SET("the program's windows")
            NSArray *asked = MBQuitCloseProgramWindows(menu, armed);
            PASS_EQUAL(Sorted(asked), expected, "its two plain windows are asked to close");
            PASS_EQUAL(DeleteRequests(), expected,
                       "they get WM_DELETE_WINDOW; its dialog, a window that cannot take the"
                       " request, its namesake on another computer and other programs get none");
        END_SET("the program's windows")

        START_SET("the active window does not decide")
            SetWindowList("_NET_ACTIVE_WINDOW", &none, 1);
            MBQuitCloseProgramWindows(menu, armed);
            PASS_EQUAL(DeleteRequests(), expected,
                       "no active window during a focus move: the token's program (Q284)");
            SetWindowList("_NET_ACTIVE_WINDOW", &other, 1);
            MBQuitCloseProgramWindows(menu, armed);
            PASS_EQUAL(DeleteRequests(), expected,
                       "another program just came forward: only the token's program (Q282)");
        END_SET("the active window does not decide")

        START_SET("a program that does not answer")
            MBQuitCloseProgramWindows(menu, armed);
            DeleteRequests();
            XWindowAttributes attributes;
            PASS(XGetWindowAttributes(display, main, &attributes) != 0,
                 "its windows stay when it ignores the request: nothing is killed (Q281)");
            XDestroyWindow(display, main);
            XSync(display, False);
            PASS_EQUAL(MBQuitCloseProgramWindows(menu, armed), @[ @((unsigned long)second) ],
                       "the window the menu was shown for gone, the program's others still close");
            DeleteRequests();
        END_SET("a program that does not answer")

        START_SET("programs that name no process")
            NSDictionary *legacy = MBXWindowRecord(menu, legacy1);
            PASS_EQUAL(Sorted(MBQuitCloseProgramWindows(menu, legacy)),
                       Sorted(@[ @((unsigned long)legacy1), @((unsigned long)legacy2) ]),
                       "without a pid the windows of the same class close");
            DeleteRequests();
            PASS_EQUAL(MBQuitCloseProgramWindows(menu, @{ @"window": @1 }), @[],
                       "a record with neither pid nor class closes nothing");
            PASS_EQUAL(MBQuitCloseProgramWindows(menu, nil), @[], "nor does none");
            PASS_EQUAL(MBQuitCloseProgramWindows(NULL, armed), @[], "nor no connection");
        END_SET("programs that name no process")

        XCloseDisplay(menu);
        XCloseDisplay(display);
    }
    MBTestXvfbStop(server);
    return 0;
}
