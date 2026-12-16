/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Menu grabbed a media key on the one keycode XKeysymToKeycode names, so a
   keyboard that sends the same keysym from another key (play on some) was
   not heard.  Every keycode that sends the keysym is grabbed now.  Needs an
   X display, whose keyboard map is the usual evdev one under Xvfb; without
   a display the test says that it did not run. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/XKBlib.h>
#import <X11/keysym.h>
#import <X11/XF86keysym.h>
#import "Testing.h"
#import "../../MenuKeycodes.h"

/* The keys whose first keysym is `keysym`, counted the slow way. */
static int KeysSending(Display *display, KeySym keysym)
{
    int minCode = 0;
    int maxCode = 0;
    int count = 0;
    XDisplayKeycodes(display, &minCode, &maxCode);
    for (int code = minCode; code <= maxCode; code++) {
        if (XkbKeycodeToKeysym(display, (KeyCode)code, 0, 0) == keysym) {
            count++;
        }
    }
    return count;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        printf("SKIP: no X display, so no keyboard map to read the media keys from\n");
        [pool release];
        return 0;
    }

    int plays = KeysSending(display, XF86XK_AudioPlay);
    NSArray *codes = MenuKeycodesForKeysym(display, XF86XK_AudioPlay);
    if (plays < 2) {
        printf("SKIP: this keyboard map has play on %d key(s), not several\n", plays);
    } else {
        PASS((int)[codes count] == plays,
             "play is grabbed on every key that sends it (%d of %d)",
             (int)[codes count], plays);
    }
    BOOL allSend = [codes count] > 0;
    for (NSNumber *code in codes) {
        KeyCode keycode = (KeyCode)[code intValue];
        allSend = allSend && (XkbKeycodeToKeysym(display, keycode, 0, 0) == XF86XK_AudioPlay
                              || keycode == XKeysymToKeycode(display, XF86XK_AudioPlay));
    }
    PASS(allSend, "and on no key that sends something else");
    PASS([codes containsObject:@((int)XKeysymToKeycode(display, XF86XK_AudioPlay))],
         "the key the keyboard map names first is among them");

    NSArray *raise = MenuKeycodesForKeysym(display, XF86XK_AudioRaiseVolume);
    PASS((int)[raise count] == KeysSending(display, XF86XK_AudioRaiseVolume) && [raise count] > 0,
         "a key on one keycode is grabbed on that one");

    PASS([MenuKeycodesForKeysym(display, NoSymbol) count] == 0,
         "no keysym names no key");
    PASS([MenuKeycodesForKeysym(NULL, XF86XK_AudioPlay) count] == 0,
         "and no display names no key either");

    XCloseDisplay(display);
    [pool release];
    return 0;
}
