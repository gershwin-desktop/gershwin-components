/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Lists the windows of all programs like a window manager does
   (_NET_CLIENT_LIST), for test displays that have none. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <xcb/xcb.h>

static xcb_atom_t atom(xcb_connection_t *x, const char *name)
{
  xcb_intern_atom_reply_t *reply
      = xcb_intern_atom_reply(x, xcb_intern_atom(x, 0, (uint16_t)strlen(name), name), NULL);
  xcb_atom_t value = reply->atom;
  free(reply);
  return value;
}

static int is_client(xcb_connection_t *x, xcb_window_t window, xcb_atom_t pid)
{
  xcb_get_property_reply_t *property = xcb_get_property_reply(
      x, xcb_get_property(x, 0, window, pid, XCB_GET_PROPERTY_TYPE_ANY, 0, 1), NULL);
  xcb_get_window_attributes_reply_t *attributes
      = xcb_get_window_attributes_reply(x, xcb_get_window_attributes(x, window), NULL);
  int result = property && property->format == 32 && attributes && !attributes->override_redirect
               && attributes->map_state == XCB_MAP_STATE_VIEWABLE;
  free(property);
  free(attributes);
  return result;
}

int main(void)
{
  xcb_connection_t *x = xcb_connect(NULL, NULL);
  xcb_window_t root, clients[64];
  xcb_atom_t list, pid;
  if (xcb_connection_has_error(x))
    {
      fprintf(stderr, "client-list: no display\n");
      return 1;
    }
  root = xcb_setup_roots_iterator(xcb_get_setup(x)).data->root;
  list = atom(x, "_NET_CLIENT_LIST");
  pid = atom(x, "_NET_WM_PID");
  while (!xcb_connection_has_error(x))
    {
      xcb_query_tree_reply_t *tree = xcb_query_tree_reply(x, xcb_query_tree(x, root), NULL);
      uint32_t count = 0;
      if (tree == NULL)
        {
          break;
        }
      for (int i = 0; i < xcb_query_tree_children_length(tree) && count < 64; i++)
        {
          if (is_client(x, xcb_query_tree_children(tree)[i], pid))
            {
              clients[count++] = xcb_query_tree_children(tree)[i];
            }
        }
      free(tree);
      xcb_change_property(x, XCB_PROP_MODE_REPLACE, root, list, XCB_ATOM_WINDOW, 32, count, clients);
      xcb_flush(x);
      usleep(200000);
    }
  return 0;
}
