/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "WindowSwitchContext.h"
#import "MenuUtils.h"
#import "MenuProtocolManager.h"
#import <AppKit/AppKit.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>

@implementation WindowSwitchContext

+ (instancetype)contextForWindow:(unsigned long)windowId
                 protocolManager:(MenuProtocolManager *)pm
{
    if (windowId == 0) {
        return nil;
    }

    WindowSwitchContext *ctx = [[WindowSwitchContext alloc] init];
    ctx.windowId = windowId;

    /* Check if this is a Menu.app-owned window (should be ignored).
       Also match by PID to catch NSMenuWindow popups that [NSApp
       windowWithWindowNumber:] does not track (e.g. results menu popup). */
    ctx.isSelfWindow = ([NSApp windowWithWindowNumber:windowId] != nil);
    if (!ctx.isSelfWindow) {
        pid_t windowPID = [MenuUtils getWindowPID:windowId];
        ctx.isSelfWindow = (windowPID == [[NSProcessInfo processInfo] processIdentifier]);
    }
    if (ctx.isSelfWindow) {
        return ctx;
    }

    /* PID - single X11 round-trip */
    ctx.pid = [MenuUtils getWindowPID:windowId];

    /* App name - may require several X11 property reads but done once */
    @try {
        ctx.appName = [MenuUtils getApplicationNameForWindow:windowId];
    } @catch (NSException *exception __attribute__((unused))) {
        ctx.appName = nil;
    }

    /* Window type and validity, asked on one fresh connection (see
       +[MenuUtils isWindowValid:] for why not the shared one) instead of
       one per question; this runs on every focus change.  A window that is
       mapped exists, so mapped is all validity needs. */
    Display *display = XOpenDisplay(NULL);
    if (display) {
        ctx.isDialog  = [MenuUtils isDialogWindow:windowId onDisplay:display];
        ctx.isDesktop = [MenuUtils isDesktopWindow:windowId onDisplay:display];
        ctx.isValid   = [MenuUtils isWindowMapped:windowId onDisplay:display];
        XCloseDisplay(display);
    }

    /* Menu availability - protocol manager lookup */
    ctx.hasRegisteredMenu = [pm hasMenuForWindow:windowId];

    return ctx;
}

@end
