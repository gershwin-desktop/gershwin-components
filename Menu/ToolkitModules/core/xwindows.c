/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "xwindows.h"

#define MAX_WINDOWS 256

static xcb_connection_t *gX;
static xcb_window_t gRoot;
static xcb_atom_t gClientList, gActiveWindow, gWindowPid;

static xcb_atom_t atom(const char *name)
{
  xcb_intern_atom_reply_t *reply
      = xcb_intern_atom_reply(gX, xcb_intern_atom(gX, 0, (uint16_t)strlen(name), name), NULL);
  xcb_atom_t value = reply ? reply->atom : XCB_ATOM_NONE;
  free(reply);
  return value;
}

/* Reads up to max 32 bit values and returns how many there are. */
static int property(xcb_window_t window, xcb_atom_t name, uint32_t *values, int max)
{
  xcb_get_property_reply_t *reply = xcb_get_property_reply(
      gX, xcb_get_property(gX, 0, window, name, XCB_GET_PROPERTY_TYPE_ANY, 0, (uint32_t)max), NULL);
  int count = 0;
  if (reply != NULL && reply->format == 32)
    {
      count = xcb_get_property_value_length(reply) / 4;
      memcpy(values, xcb_get_property_value(reply), (size_t)count * 4);
    }
  free(reply);
  return count;
}

static int is_ours(xcb_window_t window)
{
  uint32_t pid;
  return property(window, gWindowPid, &pid, 1) == 1 && pid == (uint32_t)getpid();
}

xcb_window_t gad_x_active_window(void)
{
  uint32_t window;
  return property(gRoot, gActiveWindow, &window, 1) == 1 && window != 0 && is_ours(window) ? window : 0;
}

int gad_x_windows(xcb_window_t *windows, int max)
{
  uint32_t all[MAX_WINDOWS];
  int count = property(gRoot, gClientList, all, MAX_WINDOWS);
  int ours = 0;
  for (int i = 0; i < count && ours < max; i++)
    {
      if (is_ours(all[i]))
        {
          windows[ours++] = all[i];
        }
    }
  return ours;
}

xcb_connection_t *gad_x_connect(xcb_window_t *root)
{
  int screen;
  xcb_screen_iterator_t screens;

  gX = xcb_connect(NULL, &screen);
  if (xcb_connection_has_error(gX))
    {
      fprintf(stderr, "appmenu-do: cannot connect to the X server\n");
      return NULL;
    }
  screens = xcb_setup_roots_iterator(xcb_get_setup(gX));
  while (screen-- > 0)
    {
      xcb_screen_next(&screens);
    }
  gRoot = screens.data->root;
  gClientList = atom("_NET_CLIENT_LIST");
  gActiveWindow = atom("_NET_ACTIVE_WINDOW");
  gWindowPid = atom("_NET_WM_PID");
  if (root != NULL)
    {
      *root = gRoot;
    }
  return gX;
}
