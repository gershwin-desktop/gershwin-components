/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBQuitAction.h"
#import "MBXFocus.h"
#import "MenuQuitPolicy.h"
#include <string.h>

NSArray *MBQuitCloseProgramWindows(Display *display, NSDictionary *armed)
{
    if (display == NULL || ![armed isKindOfClass:[NSDictionary class]]) {
        return @[];
    }
    NSMutableArray *records = [NSMutableArray array];
    for (NSNumber *window in MBXClientList(display)) {
        NSDictionary *record = MBXWindowRecord(display, (Window)[window unsignedLongValue]);
        if (record != nil) {
            [records addObject:record];
        }
    }
    NSArray *windows = MenuQuitWindowsToClose(records, armed);
    Atom protocols = XInternAtom(display, "WM_PROTOCOLS", False);
    Atom deleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", False);
    for (NSNumber *window in windows) {
        XEvent event;
        memset(&event, 0, sizeof event);
        event.xclient.type = ClientMessage;
        event.xclient.window = (Window)[window unsignedLongValue];
        event.xclient.message_type = protocols;
        event.xclient.format = 32;
        event.xclient.data.l[0] = (long)deleteWindow;
        event.xclient.data.l[1] = CurrentTime;
        XSendEvent(display, event.xclient.window, False, NoEventMask, &event);
    }
    XFlush(display);
    return windows;
}
