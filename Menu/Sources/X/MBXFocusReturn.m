/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBXFocusReturn.h"
#import "MBXFocus.h"

/* A pager's source indication: the user asked for the window, so the
   window manager focuses it instead of treating it as a program stealing
   the focus. */
static const long MBActivationSourcePager = 2;

unsigned long MBFocusReturnTarget(unsigned long previousWindow, BOOL previousWindowViewable,
                                  MBKeyboardHolder holder)
{
    if (previousWindow == 0 || !previousWindowViewable || holder == MBKeyboardHolderOther) {
        return 0;
    }
    return previousWindow;
}

BOOL MBFocusReturnAfterSearchResult(NSString *kind, SEL action)
{
    if ([kind isEqualToString:@"run"]) {
        return NO;
    }
    return action == NULL
           || ![NSStringFromSelector(action) isEqualToString:@"openApplicationBundle:"];
}

MBKeyboardHolder MBXKeyboardHolder(Display *display, pid_t menuPID)
{
    Window focus = MBXKeyboardWindow(display);
    if (focus == None || focus == DefaultRootWindow(display)) {
        return MBKeyboardHolderNobody;
    }
    NSDictionary *record = MBXWindowRecord(display, focus);
    return [record[@"pid"] intValue] == (int)menuPID ? MBKeyboardHolderMenu
                                                      : MBKeyboardHolderOther;
}

BOOL MBXReturnKeyboard(Display *display, unsigned long previousWindow, pid_t menuPID)
{
    unsigned long target = MBFocusReturnTarget(
        previousWindow, previousWindow != 0 && MBXWindowIsViewable(display, previousWindow),
        MBXKeyboardHolder(display, menuPID));
    if (target == 0) {
        return NO;
    }
    XEvent event;
    memset(&event, 0, sizeof event);
    event.xclient.type = ClientMessage;
    event.xclient.window = (Window)target;
    event.xclient.message_type = XInternAtom(display, "_NET_ACTIVE_WINDOW", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = MBActivationSourcePager;
    event.xclient.data.l[1] = CurrentTime;
    XSendEvent(display, DefaultRootWindow(display), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
    XFlush(display);
    return YES;
}
