/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <xcb/xcb.h>

#include "SessionWM.h"

#define WM_POLL_MICROSECONDS 10000

int GSSessionWindowManagerIndex(char *const names[], int count)
{
  int i;

  for (i = 0; i < count; i++)
    {
      const char *slash = strrchr(names[i], '/');
      const char *base = slash != NULL ? slash + 1 : names[i];

      if (strcmp(base, "WindowManager") == 0)
        {
          return i;
        }
    }
  return -1;
}

static double monotonic(void)
{
  struct timespec ts;

  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

/* The window the property on win names, or XCB_NONE.  A window that does
 * not exist (any more) gives an error reply, which counts as none. */
static xcb_window_t checkWindowOf(xcb_connection_t *c, xcb_window_t win, xcb_atom_t check)
{
  xcb_get_property_reply_t *r =
    xcb_get_property_reply(c, xcb_get_property(c, 0, win, check, XCB_ATOM_WINDOW, 0, 1), NULL);
  xcb_window_t named = XCB_NONE;

  if (r != NULL && r->type == XCB_ATOM_WINDOW && r->format == 32
      && xcb_get_property_value_length(r) >= 4)
    {
      named = *(xcb_window_t *)xcb_get_property_value(r);
    }
  free(r);
  return named;
}

/* The same test the X11 backend makes: the root names a window, and that
 * window names itself, so a stale property left by a window manager that
 * is gone does not count */
static int windowManagerIsReady(xcb_connection_t *c, xcb_window_t root, xcb_atom_t check)
{
  xcb_window_t named = checkWindowOf(c, root, check);

  return named != XCB_NONE && checkWindowOf(c, named, check) == named;
}

GSSessionWMResult GSSessionWaitForWindowManager(const char *display, double timeout,
                                                int (*keepWaiting)(void *ctx), void *ctx)
{
  double until = monotonic() + timeout;
  xcb_connection_t *c = NULL;
  xcb_window_t root = XCB_NONE;
  xcb_atom_t check = XCB_NONE;
  GSSessionWMResult result = GSSessionWMUnreachable;

  for (;;)
    {
      if (keepWaiting != NULL && !keepWaiting(ctx))
        {
          result = GSSessionWMGaveUp;
          break;
        }
      /* The X server may come up a moment after the session starts */
      if (c == NULL)
        {
          c = xcb_connect(display, NULL);
          if (xcb_connection_has_error(c))
            {
              xcb_disconnect(c);
              c = NULL;
            }
          else
            {
              const char *name = "_NET_SUPPORTING_WM_CHECK";
              xcb_intern_atom_reply_t *a =
                xcb_intern_atom_reply(c, xcb_intern_atom(c, 0, (uint16_t)strlen(name), name), NULL);

              root = xcb_setup_roots_iterator(xcb_get_setup(c)).data->root;
              check = a != NULL ? a->atom : XCB_NONE;
              free(a);
              result = GSSessionWMTimedOut;
            }
        }
      if (c != NULL && check != XCB_NONE && windowManagerIsReady(c, root, check))
        {
          result = GSSessionWMReady;
          break;
        }
      if (monotonic() >= until)
        {
          break;
        }
      usleep(WM_POLL_MICROSECONDS);
    }
  /* Nothing of the display is kept: the supervisor has no other use for it */
  if (c != NULL)
    {
      xcb_disconnect(c);
    }
  return result;
}
