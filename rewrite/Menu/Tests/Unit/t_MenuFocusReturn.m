/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Port of the old Menu's t_MenuFocusReturn: a window of Menu that takes
   the keyboard without becoming the active window (the search box) hands
   it back to the window that was in front when it closes, but only when
   the user did not give it to another program meanwhile; and a search
   result that brings a program forward keeps it from going back.  The
   decisions are pure; the X side is checked on a private Xvfb. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBXFocusReturn.h"
#import "MBTestXvfb.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MBFocusReturnTarget")

    const unsigned long editor = 0x1400014;
    PASS(MBFocusReturnTarget(editor, YES, MBKeyboardHolderMenu) == editor,
         "the keyboard goes back to the frontmost window while Menu still has it");
    PASS(MBFocusReturnTarget(editor, YES, MBKeyboardHolderNobody) == editor,
         "the keyboard goes back when X left it with the root window");
    PASS(MBFocusReturnTarget(editor, YES, MBKeyboardHolderOther) == 0,
         "a program the user switched to keeps the keyboard");
    PASS(MBFocusReturnTarget(editor, NO, MBKeyboardHolderNobody) == 0,
         "a window that closed meanwhile is not activated");
    PASS(MBFocusReturnTarget(0, YES, MBKeyboardHolderMenu) == 0,
         "nothing is activated when no window was frontmost");

    END_SET("MBFocusReturnTarget")

    START_SET("search results that bring a program forward")

    PASS(MBFocusReturnAfterSearchResult(@"menu", NSSelectorFromString(@"copy:")),
         "a menu command of the frontmost program gets the keyboard back to it");
    PASS(!MBFocusReturnAfterSearchResult(@"menu", NSSelectorFromString(@"openApplicationBundle:")),
         "an application chosen under Applications keeps the keyboard from going back");
    PASS(!MBFocusReturnAfterSearchResult(@"run", NULL),
         "a program started from the search keeps the keyboard from going back");
    PASS(MBFocusReturnAfterSearchResult(@"goto", NULL),
         "a folder opened from the search hands the keyboard back as before");
    PASS(MBFocusReturnAfterSearchResult(nil, NULL), "a result of no known kind hands the keyboard back");

    END_SET("search results that bring a program forward")

    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the X part\n");
        [pool release];
        return 0;
    }
    Display *display = XOpenDisplay(NULL);
    START_SET("on the X server")
        Window root = DefaultRootWindow(display);
        XSetInputFocus(display, PointerRoot, RevertToPointerRoot, CurrentTime);
        XSync(display, False);
        PASS(MBXKeyboardHolder(display, getpid()) == MBKeyboardHolderNobody,
             "the keyboard at the root is nobody's");
        Window other = XCreateSimpleWindow(display, root, 0, 0, 50, 50, 0, 0, 0);
        XMapWindow(display, other);
        XSync(display, False);
        usleep(100000);
        XSetInputFocus(display, other, RevertToPointerRoot, CurrentTime);
        XSync(display, False);
        PASS(MBXKeyboardHolder(display, getpid()) == MBKeyboardHolderOther,
             "a window that names no pid of Menu's is another program's");
        PASS(!MBXReturnKeyboard(display, other, getpid()),
             "no request while another program has the keyboard");
        XSetInputFocus(display, PointerRoot, RevertToPointerRoot, CurrentTime);
        XSync(display, False);
        PASS(MBXReturnKeyboard(display, other, getpid()),
             "the window in front before gets the keyboard back from the root");
        XUnmapWindow(display, other);
        XSync(display, False);
        PASS(!MBXReturnKeyboard(display, other, getpid()),
             "a window no longer on screen does not");
    END_SET("on the X server")
    XCloseDisplay(display);
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
