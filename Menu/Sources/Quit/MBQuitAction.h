/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

/* The Quit of the application menu Menu adds (Q281): on the X thread, the
 * windows of the program armed names (the record in the Quit item's
 * token, made when its menu was shown) are asked to close as their close
 * buttons would ask, WM_DELETE_WINDOW to each window of the same process
 * and machine (MenuQuitWindowsToClose: no dialogs, only windows that take
 * the request).  Nothing is killed: a program that does not answer stays
 * until the user ends it with Force Quit, so no unsaved work is lost
 * because Menu guessed wrong.
 *
 * The program comes from the token, never from _NET_ACTIVE_WINDOW read
 * when the key is pressed, so a key pressed while the focus moves (the
 * active window 0 for a moment, Q284) or just after another program came
 * forward (Q282) can only close the windows of the program the menu was
 * for.  Returns the windows asked. */
NSArray *MBQuitCloseProgramWindows(Display *display, NSDictionary *armed);
