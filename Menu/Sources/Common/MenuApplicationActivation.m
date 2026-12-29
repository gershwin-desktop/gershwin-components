/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuApplicationActivation.h"
#include <limits.h>
#include <stdlib.h>
#include <string.h>

pid_t MenuWindowlessProcessForExecutable(NSString *executable, NSArray *pids,
                                         NSSet *pidsOwningWindows,
                                         NSString *(^executableForPID)(pid_t pid))
{
    if ([executable length] == 0 || executableForPID == nil) {
        return 0;
    }
    for (NSNumber *number in pids) {
        if (![number isKindOfClass:[NSNumber class]]) {
            continue;
        }
        pid_t pid = (pid_t)[number intValue];
        if (pid <= 0 || [pidsOwningWindows containsObject:@(pid)]) {
            continue;
        }
        if ([executableForPID(pid) isEqualToString:executable]) {
            return pid;
        }
    }
    return 0;
}

NSString *MenuBundleExecutablePath(NSString *bundlePath)
{
    if ([bundlePath length] == 0) {
        return nil;
    }
    NSString *executable = [[NSBundle bundleWithPath:bundlePath] executablePath];
    if ([executable length] == 0) {
        return nil;
    }
    char resolved[PATH_MAX];
    if (realpath([executable fileSystemRepresentation], resolved) == NULL) {
        return executable;
    }
    return [NSString stringWithUTF8String:resolved];
}

void MenuRequestApplicationActivation(Display *display, pid_t pid)
{
    if (display == NULL || pid <= 0) {
        return;
    }
    XEvent event;
    memset(&event, 0, sizeof(event));
    event.xclient.type = ClientMessage;
    event.xclient.window = DefaultRootWindow(display);
    event.xclient.message_type = XInternAtom(display, "_ACTIVATE_APPLICATION", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = (long)pid;
    XSendEvent(display, DefaultRootWindow(display), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
    XFlush(display);
}
