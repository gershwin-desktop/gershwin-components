/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationActivator.h"

#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>

@implementation GWNotificationActivator

+ (BOOL)windowIsOwnedByPid:(int)pid display:(Display *)display window:(Window)window
{
    if (pid <= 0) {
        return NO;
    }
    Atom pidAtom = XInternAtom(display, "_NET_WM_PID", False);
    Atom type;
    int format;
    unsigned long count, after;
    unsigned char *data = NULL;
    BOOL owned = NO;
    if (XGetWindowProperty(display, window, pidAtom, 0, 1, False, XA_CARDINAL, &type, &format,
                           &count, &after, &data) == Success && data != NULL) {
        owned = count == 1 && *(unsigned long *)data == (unsigned long)pid;
        XFree(data);
    }
    return owned;
}

+ (BOOL)windowHasClassIn:(NSArray<NSString *> *)names display:(Display *)display window:(Window)window
{
    XClassHint hint = { NULL, NULL };
    if (!XGetClassHint(display, window, &hint)) {
        return NO;
    }
    NSString *instance = hint.res_name != NULL ? [NSString stringWithUTF8String:hint.res_name] : @"";
    NSString *class = hint.res_class != NULL ? [NSString stringWithUTF8String:hint.res_class] : @"";
    if (hint.res_name != NULL) {
        XFree(hint.res_name);
    }
    if (hint.res_class != NULL) {
        XFree(hint.res_class);
    }
    for (NSString *name in names) {
        if ([name length] > 0 && ([name caseInsensitiveCompare:instance] == NSOrderedSame ||
                                  [name caseInsensitiveCompare:class] == NSOrderedSame)) {
            return YES;
        }
    }
    return NO;
}

+ (BOOL)activateProgramWithPid:(int)pid names:(NSArray<NSString *> *)names
{
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        return NO;
    }
    Window root = DefaultRootWindow(display);
    Atom stacking = XInternAtom(display, "_NET_CLIENT_LIST_STACKING", False);
    Atom type;
    int format;
    unsigned long count = 0, after;
    unsigned char *data = NULL;
    Window found = 0;

    if (XGetWindowProperty(display, root, stacking, 0, 4096, False, XA_WINDOW, &type, &format,
                           &count, &after, &data) == Success && data != NULL) {
        Window *windows = (Window *)data;
        /* The list runs from the bottom of the stack to the top; the
           topmost window of the program is the one the user last used. */
        for (long pass = 0; pass < 2 && found == 0; pass++) {
            for (long i = (long)count - 1; i >= 0 && found == 0; i--) {
                BOOL match = pass == 0 ? [self windowIsOwnedByPid:pid display:display window:windows[i]]
                                       : [self windowHasClassIn:names display:display window:windows[i]];
                if (match) {
                    found = windows[i];
                }
            }
        }
        XFree(data);
    }

    if (found != 0) {
        XEvent event;
        memset(&event, 0, sizeof(event));
        event.xclient.type = ClientMessage;
        event.xclient.window = found;
        event.xclient.message_type = XInternAtom(display, "_NET_ACTIVE_WINDOW", False);
        event.xclient.format = 32;
        /* 2: from a pager or a similar tool acting for the user, who has
           just clicked. */
        event.xclient.data.l[0] = 2;
        event.xclient.data.l[1] = CurrentTime;
        XSendEvent(display, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &event);
    }
    XCloseDisplay(display);
    return found != 0;
}

@end
