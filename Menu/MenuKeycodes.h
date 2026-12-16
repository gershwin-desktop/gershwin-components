/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>

/* Every keycode of the keyboard that sends `keysym`, in ascending order.
 *
 * XKeysymToKeycode names one keycode only, while a keyboard map can put the
 * same keysym on several keys: the usual evdev map has play on three, and a
 * keyboard may send any of them.  A key is counted when `keysym` is its
 * first keysym, which is the keysym Menu's key handler reads from a press;
 * the keycode XKeysymToKeycode names is added when it is not among them, so
 * a keysym found only at a higher level is still grabbed as before.
 *
 * Empty when no key sends `keysym` or there is no display. */
NSArray<NSNumber *> *MenuKeycodesForKeysym(Display *display, KeySym keysym);
