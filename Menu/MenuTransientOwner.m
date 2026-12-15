/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuTransientOwner.h"
#import <X11/Xutil.h>

unsigned long MenuTransientOwnerWithMenu(unsigned long window, unsigned int maxDepth,
                                         unsigned long (^ownerOf)(unsigned long window),
                                         BOOL (^hasMenu)(unsigned long window))
{
  if (window == 0 || ownerOf == nil || hasMenu == nil)
    {
      return 0;
    }
  unsigned long current = window;
  for (unsigned int depth = 0; depth < maxDepth; depth++)
    {
      unsigned long owner = ownerOf(current);
      if (owner == 0 || owner == current || owner == window)
        {
          return 0;
        }
      if (hasMenu(owner))
        {
          return owner;
        }
      current = owner;
    }
  return 0;
}

unsigned long MenuTransientOwnerOfWindow(Display *display, unsigned long window)
{
  if (display == NULL || window == 0)
    {
      return 0;
    }
  Window owner = None;
  if (XGetTransientForHint(display, (Window)window, &owner) == 0 || owner == None)
    {
      return 0;
    }
  /* Asking about the root would be harmless, but it never has menus. */
  for (int i = 0; i < ScreenCount(display); i++)
    {
      if (owner == RootWindow(display, i))
        {
          return 0;
        }
    }
  return (unsigned long)owner;
}
