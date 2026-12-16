/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

/* Giving the keyboard back after Menu held it (port of the old Menu's
 * MenuFocusReturn, on the X thread's connection).  A bar menu needs none
 * of this: its keyboard grab leaves the input focus where it was, and
 * letting go of the grab is the whole return (Q240).  A window of Menu
 * that takes the keyboard without becoming the active window (the search
 * box, S7) leaves the focus at the root when it closes; then the window
 * that was in front gets it back, unless the user chose another program
 * meanwhile. */

/* Who has the keyboard when Menu gives it up. */
typedef NS_ENUM(NSInteger, MBKeyboardHolder) {
    /* One of Menu's own windows. */
    MBKeyboardHolderMenu,
    /* No window: None, PointerRoot or the root window. */
    MBKeyboardHolderNobody,
    /* A window of another program, which the user chose meanwhile. */
    MBKeyboardHolderOther
};

/* The window to activate so the keyboard goes back where it was, or 0 to
   leave the focus alone: nothing was in front, that window is gone, or
   another program has the keyboard. */
unsigned long MBFocusReturnTarget(unsigned long previousWindow, BOOL previousWindowViewable,
                                  MBKeyboardHolder holder);

/* Whether closing the search box after the chosen result hands the
   keyboard back: not for a result that brings a program forward (an
   application, a program to run), which would put the old window in front
   of it again. */
BOOL MBFocusReturnAfterSearchResult(NSString *kind, SEL action);

/* Who has the X input focus now; Menu's windows are those of pid. */
MBKeyboardHolder MBXKeyboardHolder(Display *display, pid_t menuPID);

/* Asks the window manager to activate previousWindow again when
   MBFocusReturnTarget says so, as a pager does, so the program is told it
   has the focus.  Returns whether a request was sent. */
BOOL MBXReturnKeyboard(Display *display, unsigned long previousWindow, pid_t menuPID);
