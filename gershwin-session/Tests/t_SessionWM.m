/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* t_SessionWM.m - which supervised app is the window manager, and waiting
 * until a window manager is ready on the display.  The waiting is checked
 * against a private Xvfb this test starts itself, with the window manager's
 * check window faked through xcb; without Xvfb those checks are skipped. */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <xcb/xcb.h>
#include "SessionWM.h"

static pid_t xvfb = 0;
static char displayName[32];

static double now(void)
{
  struct timespec ts;

  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

/* A private X server, so the test never touches the user's display */
static xcb_connection_t *startXvfb(void)
{
  int n = 150 + (int)(getpid() % 80);
  double until;

  snprintf(displayName, sizeof(displayName), ":%d", n);
  xvfb = fork();
  if (xvfb == 0)
    {
      execlp("Xvfb", "Xvfb", displayName, "-nolisten", "tcp", "-screen", "0", "640x480x24",
             (char *)NULL);
      _exit(127);
    }
  until = now() + 5.0;
  while (now() < until)
    {
      xcb_connection_t *c = xcb_connect(displayName, NULL);

      if (!xcb_connection_has_error(c))
        {
          return c;
        }
      xcb_disconnect(c);
      if (waitpid(xvfb, NULL, WNOHANG) == xvfb)
        {
          break;
        }
      usleep(20000);
    }
  return NULL;
}

static xcb_atom_t atomNamed(xcb_connection_t *c, const char *name)
{
  xcb_intern_atom_reply_t *r = xcb_intern_atom_reply(c, xcb_intern_atom(c, 0, (uint16_t)strlen(name), name), NULL);
  xcb_atom_t a = r ? r->atom : XCB_ATOM_NONE;

  free(r);
  return a;
}

static void setCheck(xcb_connection_t *c, xcb_window_t on, xcb_window_t value)
{
  xcb_change_property(c, XCB_PROP_MODE_REPLACE, on, atomNamed(c, "_NET_SUPPORTING_WM_CHECK"),
                      XCB_ATOM_WINDOW, 32, 1, &value);
  xcb_flush(c);
}

static void clearCheck(xcb_connection_t *c, xcb_window_t on)
{
  xcb_delete_property(c, on, atomNamed(c, "_NET_SUPPORTING_WM_CHECK"));
  xcb_flush(c);
}

static xcb_window_t makeWindow(xcb_connection_t *c, xcb_window_t root)
{
  xcb_window_t w = xcb_generate_id(c);

  xcb_create_window(c, XCB_COPY_FROM_PARENT, w, root, 0, 0, 1, 1, 0, XCB_WINDOW_CLASS_INPUT_ONLY,
                    XCB_COPY_FROM_PARENT, 0, NULL);
  xcb_flush(c);
  return w;
}

static xcb_window_t readyRoot;
static xcb_window_t readyCheck;

/* A window manager finishing its start while the session waits */
static void *becomeReadySoon(void *unused)
{
  xcb_connection_t *w = xcb_connect(displayName, NULL);

  usleep(150000);
  setCheck(w, readyRoot, readyCheck);
  // A round trip, so the change is made before the connection closes
  free(xcb_get_input_focus_reply(w, xcb_get_input_focus(w), NULL));
  xcb_disconnect(w);
  return NULL;
}

static int stopAfterCalls = -1;

static int keepWaiting(void *ctx)
{
  int *calls = ctx;

  (*calls)++;
  return stopAfterCalls < 0 || *calls < stopAfterCalls;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* The window manager is found by its name, bare or as a path */
  {
    char *names[] = { "Workspace", "Menu", "WindowManager" };
    char *paths[] = { "/System/Applications/Workspace.app/Workspace",
                      "/System/Library/CoreServices/Applications/WindowManager.app/WindowManager" };
    char *none[] = { "Workspace", "Menu", "WindowManagerHelper", "MyWindowManager" };

    PASS(GSSessionWindowManagerIndex(names, 3) == 2, "WindowManager is found among the apps");
    PASS(GSSessionWindowManagerIndex(paths, 2) == 1, "a path to WindowManager counts too");
    /* The name as the session log writes it. This also keeps a string
     * object longer than eight characters in the file (shorter ones live
     * in the pointer itself): in a file without one, clang's runtime setup
     * refers to a constant string section that the GNU linker cannot
     * resolve, and the tool does not link. */
    PASS_EQUAL(([[NSString stringWithUTF8String:paths[GSSessionWindowManagerIndex(paths, 2)]] lastPathComponent]),
               @"WindowManager", "the path found names the window manager");
    PASS(GSSessionWindowManagerIndex(none, 4) == -1, "names that only contain it do not count");
    PASS(GSSessionWindowManagerIndex(names, 0) == -1, "no apps, no window manager");
  }

  /* A display that cannot be reached is not waited on past the timeout */
  {
    int calls = 0;
    double t = now();
    int r = GSSessionWaitForWindowManager(":4999", 0.3, keepWaiting, &calls);

    PASS(r == GSSessionWMUnreachable, "an unreachable display is reported as such");
    PASS(now() - t < 1.0, "and it is given up on after the timeout");
  }

  xcb_connection_t *c = startXvfb();
  if (c == NULL)
    {
      testHopeful = YES;
      PASS(0, "Xvfb runs (the display checks need it)");
      testHopeful = NO;
    }
  else
    {
      xcb_window_t root = xcb_setup_roots_iterator(xcb_get_setup(c)).data->root;
      xcb_window_t check = makeWindow(c, root);
      xcb_window_t other = makeWindow(c, root);
      int calls = 0;
      double t;
      int r;

      t = now();
      r = GSSessionWaitForWindowManager(displayName, 0.3, keepWaiting, &calls);
      PASS(r == GSSessionWMTimedOut, "without a window manager the wait times out");
      PASS(now() - t >= 0.25 && now() - t < 1.0, "after about the time given");

      setCheck(c, root, check);
      r = GSSessionWaitForWindowManager(displayName, 0.3, keepWaiting, &calls);
      PASS(r == GSSessionWMTimedOut, "a check window that does not name itself is not enough");

      setCheck(c, check, other);
      r = GSSessionWaitForWindowManager(displayName, 0.3, keepWaiting, &calls);
      PASS(r == GSSessionWMTimedOut, "nor one that names another window");

      setCheck(c, root, 0x7fffff0);
      r = GSSessionWaitForWindowManager(displayName, 0.3, keepWaiting, &calls);
      PASS(r == GSSessionWMTimedOut, "nor a root that names a window that does not exist");

      setCheck(c, root, check);
      setCheck(c, check, check);
      t = now();
      r = GSSessionWaitForWindowManager(displayName, 3.0, keepWaiting, &calls);
      PASS(r == GSSessionWMReady, "a check window that names itself means the window manager is ready");
      PASS(now() - t < 0.2, "and the wait ends at once");

      clearCheck(c, root);
      stopAfterCalls = calls + 3;
      t = now();
      r = GSSessionWaitForWindowManager(displayName, 3.0, keepWaiting, &calls);
      PASS(r == GSSessionWMGaveUp, "the wait ends when the caller stops waiting");
      PASS(now() - t < 0.5, "without running into the timeout");
      stopAfterCalls = -1;

      /* The window manager comes up while the session waits for it */
      pthread_t wm;
      readyRoot = root;
      readyCheck = check;
      pthread_create(&wm, NULL, becomeReadySoon, NULL);
      t = now();
      r = GSSessionWaitForWindowManager(displayName, 3.0, keepWaiting, &calls);
      PASS(r == GSSessionWMReady && now() - t >= 0.1 && now() - t < 0.5,
           "a window manager that becomes ready during the wait is seen soon after");
      pthread_join(wm, NULL);

      xcb_disconnect(c);
      kill(xvfb, SIGTERM);
      waitpid(xvfb, NULL, 0);
    }

  [arp release];
  return 0;
}
