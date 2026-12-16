/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

/* What MenuNext reads about windows (Module "Focus").  Each function makes
 * its requests on the connection it is given, which is the X thread's own
 * one; a window that vanished meanwhile simply reads as absent.  Every X
 * status is checked against its documented success value (nonzero for
 * XGetWindowAttributes, XQueryTree and XGetClassHint, Success for
 * XGetWindowProperty; Q064). */

/* The window's record (keys of MenuQuitPolicy.h): "window", "pid" (0 when
   it does not say, Q068), "machine", "class", "instance", "transient",
   "transientFor", "deletable", "gnustep", "title", "dialog", "desktop",
   and "executable" for a window of this computer (Q280).  nil when the
   window is gone. */
NSDictionary *MBXWindowRecord(Display *display, Window window);

/* Viewable, not only mapped: a window under an unmapped ancestor is not on
   screen (Q066). */
BOOL MBXWindowIsViewable(Display *display, Window window);

/* A window that can carry a program's menus: viewable, not
   override-redirect, managed by the window manager (WM_STATE) or a GNUstep
   window, and of type normal, dialog or utility or none (Q058). */
BOOL MBXIsRealApplicationWindow(Display *display, Window window);

/* A dialog: its type (dialog, utility, splash, toolbar, menu),
   WM_TRANSIENT_FOR, the modal state, or a class naming a dialog (about,
   help, preferences ...) (Q060). */
BOOL MBXIsDialogWindow(Display *display, Window window);

/* The type _NET_WM_WINDOW_TYPE_DESKTOP among the window's types (Q061). */
BOOL MBXIsDesktopWindow(Display *display, Window window);

/* The first top-level window of desktop type, 0 for none. */
Window MBXFindDesktopWindow(Display *display);

/* The viewable top-level input-output windows, without override-redirect
   ones (menus, tooltips; Q067): the one scan of the tree at start. */
NSArray *MBXTopLevelWindows(Display *display);

/* The window WM_TRANSIENT_FOR names, 0 for none or the root (Q043). */
Window MBXTransientFor(Display *display, Window window);

/* _NET_ACTIVE_WINDOW, 0 when absent (Q022). */
Window MBXActiveWindow(Display *display);

/* _ACTIVE_APPLICATION: the window manager's program in front. */
pid_t MBXActiveApplication(Display *display);

/* The window with the keyboard, 0 for None and PointerRoot (Q021). */
Window MBXKeyboardWindow(Display *display);

/* _NET_CLIENT_LIST: the managed windows. */
NSArray *MBXClientList(Display *display);

/* Lets a focus fact through only when it differs from the last one let
   through (Q041, Q046): repeated reports of the same window and program
   reach the bar once, and a window given back after "none" (a modal
   session's end) reaches it again because "none" came in between. */
typedef struct {
    BOOL started;
    unsigned long window;
    pid_t application;
} MBXFocusFilter;

BOOL MBXFocusFilterPasses(MBXFocusFilter *filter, unsigned long window, pid_t application);

/* The windows whose DestroyNotify the X thread saw, so that
 * _NET_ACTIVE_WINDOW still naming one of them is not believed (S39): the
 * window manager clears it a moment after the window is destroyed, and a
 * report of the dead window in between could bring its menus back.  At
 * most MBXDestroyedLimit are remembered; past that the memory starts
 * again (a window destroyed that long ago is no longer named active). */
extern const NSUInteger MBXDestroyedLimit;

void MBXNoteDestroyed(NSMutableSet *destroyed, unsigned long window);

/* Whether window, named by _NET_ACTIVE_WINDOW, stands.  Attributes that
   cannot be read are trusted while the window manager reparents the window
   (Q057), unless its DestroyNotify was seen.  Attributes that can be read
   mean the window is there, under an id the X server gave out again, so
   its destroyed mark goes. */
BOOL MBXActiveWindowStands(NSMutableSet *destroyed, unsigned long window, BOOL readable);
