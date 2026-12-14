/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef MENU_X_ERROR_TRAP_H
#define MENU_X_ERROR_TRAP_H

#import <X11/Xlib.h>

/* Xlib has one error handler for the whole process, but Menu talks to the X
 * server over several connections from several threads.  Swapping the
 * handler around a call ran the swapped-in one for the errors of every other
 * connection too, on whichever thread read them, while the swapping code
 * could restore a handler another thread had just put in.  So one handler is
 * installed for good, and code that wants the errors of its requests sets a
 * trap on its connection for as long as it needs them.  A trap gets the
 * errors of its own connection only, whichever thread reads them. */
typedef struct MenuXErrorTrap {
  Display *display;
  /* Called for every error the trap catches, when set. */
  void (*onError)(XErrorEvent *event, void *context);
  void *context;
  /* The first error caught since the trap was set, 0 for none, and the
   * resource it named. */
  int errorCode;
  unsigned long resourceId;
  struct MenuXErrorTrap *next;
} MenuXErrorTrap;

/* Installs the handler in front of whichever one is current, which keeps
 * the errors no trap catches.  Called again after another library put in
 * its own handler, it moves back in front of that one. */
void MenuXErrorTrapInstall(void);

/* Sets a trap on display.  When traps on one connection overlap, the one
 * set last catches its errors.  onError may be NULL. */
void MenuXErrorTrapPush(MenuXErrorTrap *trap, Display *display,
                        void (*onError)(XErrorEvent *event, void *context), void *context);

/* Waits until the server has answered every request sent so far, removes
 * the trap and returns the first error it caught, 0 for none. */
int MenuXErrorTrapPop(MenuXErrorTrap *trap);

#endif
