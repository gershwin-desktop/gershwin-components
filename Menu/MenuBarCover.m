/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "MenuBarCover.h"

#include <X11/Xlib.h>
#include <X11/Xatom.h>

@implementation MenuBarCover
{
  /* A connection of its own, so that no other reader takes its events. */
  Display *_display;
  Atom _property;
  Window _window;
  void (^_handler)(BOOL);
}

- (instancetype) initWithHandler: (void (^)(BOOL covered))handler
{
  if ((self = [super init]) == nil)
    {
      return nil;
    }
  _display = XOpenDisplay(NULL);
  if (_display == NULL)
    {
      NSLog(@"MenuBarCover: cannot open the X display");
      return self;
    }
  _handler = [handler copy];
  _property = XInternAtom(_display, "_GERSHWIN_MENU_BAR_COVERED", False);
  XSelectInput(_display, DefaultRootWindow(_display), PropertyChangeMask);
  for (NSString *mode in [self modes])
    {
      [[NSRunLoop currentRunLoop]
        addEvent: (void *)(intptr_t)ConnectionNumber(_display)
            type: ET_RDESC watcher: self forMode: mode];
    }
  [self update];
  /* What update read along with its replies has no other wakeup. */
  [self receivedEvent: NULL type: ET_RDESC extra: NULL
              forMode: NSDefaultRunLoopMode];
  return self;
}

/* Also while a menu or a panel is up. */
- (NSArray *) modes
{
  return @[ NSDefaultRunLoopMode, @"NSEventTrackingRunLoopMode",
            @"NSModalPanelRunLoopMode" ];
}

/* The window the property names, or None if there is no such window.  The
   server is held, so it cannot go between being found and being watched. */
- (Window) coveringWindow
{
  Window root = DefaultRootWindow(_display), window = None, found = None;
  Window parent, *children = NULL;
  unsigned long count = 0, rest = 0;
  unsigned int n = 0;
  unsigned char *data = NULL;
  Atom type = None;
  int format = 0;

  XGrabServer(_display);
  if (XGetWindowProperty(_display, root, _property, 0, 1, False, XA_WINDOW,
                         &type, &format, &count, &rest, &data) == Success
      && type == XA_WINDOW && format == 32 && count == 1)
    {
      window = *(Window *)data;
    }
  if (data != NULL)
    {
      XFree(data);
    }
  if (window != None
      && XQueryTree(_display, root, &root, &parent, &children, &n))
    {
      for (unsigned int i = 0; i < n && found == None; i++)
        {
          if (children[i] == window)
            {
              found = window;
              XSelectInput(_display, window, StructureNotifyMask);
            }
        }
      if (children != NULL)
        {
          XFree(children);
        }
    }
  XUngrabServer(_display);
  XFlush(_display);
  return found;
}

- (void) update
{
  Window window = [self coveringWindow];
  BOOL changed = (window != None) != (_window != None);

  _window = window;
  if (changed)
    {
      _handler(window != None);
    }
}

- (void) receivedEvent: (void *)data
                  type: (RunLoopEventType)type
                 extra: (void *)extra
               forMode: (NSString *)mode
{
  BOOL look = NO;

  /* XPending also flushes and reads; replies read in between may have
     queued events, so this drains until there are none. */
  do
    {
      while (XPending(_display))
        {
          XEvent event;

          XNextEvent(_display, &event);
          if ((event.type == PropertyNotify
               && event.xproperty.atom == _property)
              || (event.type == DestroyNotify
                  && event.xdestroywindow.window == _window))
            {
              look = YES;
            }
        }
      if (look)
        {
          look = NO;
          [self update];
        }
    }
  while (XEventsQueued(_display, QueuedAlready) > 0);
}

- (void) dealloc
{
  if (_display != NULL)
    {
      for (NSString *mode in [self modes])
        {
          [[NSRunLoop currentRunLoop]
            removeEvent: (void *)(intptr_t)ConnectionNumber(_display)
                   type: ET_RDESC forMode: mode all: YES];
        }
      XCloseDisplay(_display);
    }
#if !__has_feature(objc_arc)
  [_handler release];
  [super dealloc];
#endif
}

@end
