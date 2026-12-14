/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Menu swapped Xlib's one process-wide error handler around its calls.  An
   error another thread got on its own connection meanwhile ran the
   swapped-in handler on that thread: it changed state the main thread was
   using at the same time and was taken for an error of the swapping code.
   Menu aborted in Xlib now and then while windows came and went.  An error
   trap gets the errors of its own connection only.  Needs an X display;
   without one the test reports that it did not run. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#include <pthread.h>
#import "Testing.h"
#import "../../MenuXErrorTrap.h"

static const Window kNoSuchWindow = 0x1fffff;
static int chainedErrors = 0;
static volatile int stopNoise = 0;

static int CountingHandler(Display *d, XErrorEvent *e)
{
  chainedErrors++;
  return 0;
}

static int callbackErrors = 0;

static void CountError(XErrorEvent *event, void *context)
{
  callbackErrors += (context == &callbackErrors && event->error_code == BadWindow);
}

/* Another thread reading the trapped connection, as Menu's shortcut thread
   reads replies off the connection the main thread grabs keys on. */
static void *ReadConnection(void *arg)
{
  XSync((Display *)arg, False);
  return NULL;
}

/* Another thread on a connection of its own, asking about a window that
   does not exist, as Menu's window monitor does when a window closes. */
static void *MakeNoise(void *arg)
{
  Display *dpy = (Display *)arg;
  while (!stopNoise)
    {
      XWindowAttributes attrs;
      XGetWindowAttributes(dpy, kNoSuchWindow, &attrs);
    }
  return NULL;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Display *mine = XOpenDisplay(NULL);
  Display *other = XOpenDisplay(NULL);

  if (mine == NULL || other == NULL)
    {
      fprintf(stderr, "t_MenuXErrorTrap: no X display, not run\n");
      [arp release];
      return 0;
    }

  XSetErrorHandler(CountingHandler);
  MenuXErrorTrapInstall();

  MenuXErrorTrap trap;
  XWindowAttributes attrs;

  MenuXErrorTrapPush(&trap, mine, NULL, NULL);
  XGetWindowAttributes(mine, kNoSuchWindow, &attrs);
  PASS(MenuXErrorTrapPop(&trap) == BadWindow, "a trap catches the error of its own request");
  PASS(trap.resourceId == kNoSuchWindow, "and the resource it named");

  pthread_t noise;
  pthread_create(&noise, NULL, MakeNoise, other);
  int caughtFromOthers = 0;
  for (int i = 0; i < 2000; i++)
    {
      MenuXErrorTrapPush(&trap, mine, NULL, NULL);
      XGetWindowAttributes(mine, DefaultRootWindow(mine), &attrs);
      if (MenuXErrorTrapPop(&trap) != 0)
        {
          caughtFromOthers++;
        }
    }
  stopNoise = 1;
  pthread_join(noise, NULL);
  PASS(caughtFromOthers == 0, "errors on another connection never reach the trap (%d)",
       caughtFromOthers);

  MenuXErrorTrap outer, inner;
  MenuXErrorTrapPush(&outer, mine, NULL, NULL);
  MenuXErrorTrapPush(&inner, other, NULL, NULL);
  XGetWindowAttributes(mine, kNoSuchWindow, &attrs);
  int innerError = MenuXErrorTrapPop(&inner);
  PASS(innerError == 0 && MenuXErrorTrapPop(&outer) == BadWindow,
       "a nested trap on another connection leaves the error to the trap on this one");

  pthread_t reader;
  MenuXErrorTrapPush(&trap, mine, CountError, &callbackErrors);
  XUnmapWindow(mine, kNoSuchWindow);
  XFlush(mine);
  pthread_create(&reader, NULL, ReadConnection, mine);
  pthread_join(reader, NULL);
  PASS(callbackErrors == 1, "an error another thread reads off the connection reaches its trap");
  PASS(MenuXErrorTrapPop(&trap) == BadWindow, "and counts as the trap's error");

  chainedErrors = 0;
  XGetWindowAttributes(mine, kNoSuchWindow, &attrs);
  XSync(mine, False);
  PASS(chainedErrors == 0, "a window that is gone is no error worth handling");

  XFreePixmap(mine, kNoSuchWindow);
  XSync(mine, False);
  PASS(chainedErrors > 0, "other errors no trap catches reach the handler installed before");

  XCloseDisplay(other);
  XCloseDisplay(mine);
  [arp release];
  return 0;
}
