/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ActionSearchBox.h"
/* GSDisplayServer.h declares a few methods without a return type, which
   this build warns about; the header is gnustep-gui's, not ours. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmissing-method-return-type"
#import <GNUstepGUI/GSDisplayServer.h>
#pragma clang diagnostic pop
#import <X11/Xlib.h>
#import <X11/Xatom.h>

NSString *ActionSearchFieldText(NSWindow *window, NSTextField *field)
{
    /* Each showing of the results ends the field's editing while the field
       editor keeps the keyboard, so the field is not told about the keys
       typed after it; only the editor has them. */
    NSText *editor = [window fieldEditor:NO forObject:field];
    if (editor != nil && [window firstResponder] == editor) {
        return [[editor string] copy] ?: @"";
    }
    return [field stringValue] ?: @"";
}

NSWindow *ActionSearchMakeBoxWindow(Class windowClass, NSRect contentRect)
{
    NSWindow *window = [[windowClass alloc] initWithContentRect:contentRect
                                                      styleMask:NSBorderlessWindowMask
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
    [window setLevel:NSStatusWindowLevel];
    [window setHasShadow:NO];
    [window setOpaque:NO];
    [window setBackgroundColor:[NSColor clearColor]];
    [window setReleasedWhenClosed:NO];
    /* Never let the activation cycle hide and re-show the box: it is closed
       explicitly, and being remembered across a deactivate would reopen it
       the moment the user clicks back on the menu bar. */
    [window setHidesOnDeactivate:NO];

    GSDisplayServer *server = GSServerForWindow(window);
    Display *display = (Display *)[server serverDevice];
    Window xid = (Window)(uintptr_t)[server windowDevice:(int)[window windowNumber]];
    if (display != NULL && xid != None) {
        Atom dock = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DOCK", False);
        XChangeProperty(display, xid, XInternAtom(display, "_NET_WM_WINDOW_TYPE", False),
                        XA_ATOM, 32, PropModeReplace, (unsigned char *)&dock, 1);
        XFlush(display);
    }
    return window;
}
