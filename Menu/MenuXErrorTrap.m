/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "MenuXErrorTrap.h"
#include <pthread.h>

/* Set before Menu starts the threads that talk to the X server, read from
 * every thread afterwards. */
static XErrorHandler chainedHandler = NULL;

/* The traps set, the one set last first.  Xlib calls the handler without
 * its display lock held, so the list has a lock of its own. */
static pthread_mutex_t trapsLock = PTHREAD_MUTEX_INITIALIZER;
static MenuXErrorTrap *traps = NULL;

static int MenuXErrorTrapHandler(Display *display, XErrorEvent *event)
{
  Bool caught = False;

  pthread_mutex_lock(&trapsLock);
  for (MenuXErrorTrap *trap = traps; trap != NULL && !caught; trap = trap->next) {
    if (trap->display != display) {
      continue;
    }
    if (trap->errorCode == 0) {
      trap->errorCode = event->error_code;
      trap->resourceId = event->resourceid;
    }
    if (trap->onError != NULL) {
      trap->onError(event, trap->context);
    }
    caught = True;
  }
  pthread_mutex_unlock(&trapsLock);

  /* Windows go away between a scan and the next request about them; these
   * errors say nothing and would flood the log. */
  if (caught || event->error_code == BadWindow || event->error_code == BadDrawable) {
    return 0;
  }
  return chainedHandler != NULL ? chainedHandler(display, event) : 0;
}

void MenuXErrorTrapInstall(void)
{
  XErrorHandler previous = XSetErrorHandler(MenuXErrorTrapHandler);
  if (previous != MenuXErrorTrapHandler) {
    chainedHandler = previous;
  }
}

void MenuXErrorTrapPush(MenuXErrorTrap *trap, Display *display,
                        void (*onError)(XErrorEvent *event, void *context), void *context)
{
  trap->display = display;
  trap->onError = onError;
  trap->context = context;
  trap->errorCode = 0;
  trap->resourceId = 0;

  pthread_mutex_lock(&trapsLock);
  trap->next = traps;
  traps = trap;
  pthread_mutex_unlock(&trapsLock);
}

int MenuXErrorTrapPop(MenuXErrorTrap *trap)
{
  XSync(trap->display, False);

  pthread_mutex_lock(&trapsLock);
  for (MenuXErrorTrap **link = &traps; *link != NULL; link = &(*link)->next) {
    if (*link == trap) {
      *link = trap->next;
      break;
    }
  }
  pthread_mutex_unlock(&trapsLock);
  return trap->errorCode;
}
