/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuFocusReturn.h"
#import "MenuUtils.h"

#import <X11/Xlib.h>
#import <unistd.h>

/* The source indication of a pager in a _NET_ACTIVE_WINDOW request: the
 * user asked for the window, so the window manager focuses and raises it
 * instead of treating the request as an application stealing the focus. */
static const long kActivationSourcePager = 2;

unsigned long MenuFocusReturnTarget(unsigned long previousWindow,
                                    BOOL previousWindowViewable,
                                    MenuKeyboardHolder holder)
{
    if (previousWindow == 0 || !previousWindowViewable) {
        return 0;
    }
    /* The user clicked another window or switched applications while the
       search was open: that choice stands. */
    if (holder == MenuKeyboardHolderOther) {
        return 0;
    }
    return previousWindow;
}

BOOL MenuFocusReturnAfterSearchResult(NSString *kind, SEL action)
{
    if ([kind isEqualToString:@"run"]) {
        return NO;
    }
    if (action != NULL
        && [NSStringFromSelector(action) isEqualToString:@"openApplicationBundle:"]) {
        return NO;
    }
    return YES;
}

@implementation MenuFocusReturn

+ (BOOL)isWindowOfMenu:(unsigned long)window
{
    return window != 0 && [MenuUtils getWindowPID:window] == getpid();
}

+ (unsigned long)frontmostWindowOfOtherProgram
{
    unsigned long active = [MenuUtils getActiveWindowFresh];
    if ([self isWindowOfMenu:active]) {
        return 0;
    }
    return active;
}

+ (MenuKeyboardHolder)currentKeyboardHolder
{
    /* Fresh connection: the shared display is used from other threads. */
    Display *display = XOpenDisplay(NULL);
    if (!display) {
        return MenuKeyboardHolderOther;
    }
    Window focus = None;
    int revert = 0;
    XGetInputFocus(display, &focus, &revert);
    Window root = DefaultRootWindow(display);
    XCloseDisplay(display);

    if (focus == None || focus == PointerRoot || focus == root) {
        return MenuKeyboardHolderNobody;
    }
    if ([self isWindowOfMenu:focus]) {
        return MenuKeyboardHolderMenu;
    }
    return MenuKeyboardHolderOther;
}

+ (BOOL)returnKeyboardToWindow:(unsigned long)previousWindow
{
    if (previousWindow == 0) {
        return NO;
    }
    unsigned long target = MenuFocusReturnTarget(previousWindow,
                                                 [MenuUtils isWindowMapped:previousWindow],
                                                 [self currentKeyboardHolder]);
    if (target == 0) {
        return NO;
    }

    Display *display = XOpenDisplay(NULL);
    if (!display) {
        return NO;
    }
    Window root = DefaultRootWindow(display);
    XEvent event;
    memset(&event, 0, sizeof(event));
    event.xclient.type = ClientMessage;
    event.xclient.window = (Window)target;
    event.xclient.message_type = XInternAtom(display, "_NET_ACTIVE_WINDOW", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = kActivationSourcePager;
    event.xclient.data.l[1] = CurrentTime;
    event.xclient.data.l[2] = 0;
    XSendEvent(display, root, False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
    XSync(display, False);
    XCloseDisplay(display);
    return YES;
}

@end
