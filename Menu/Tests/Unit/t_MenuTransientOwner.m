/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which window's menus the bar shows for a dialog without menus of its
   own: the window it belongs to, or the one that one belongs to. */

#import <Foundation/Foundation.h>
#import <X11/Xutil.h>
#import "Testing.h"
#import "MenuTransientOwner.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* 30 belongs to 20, 20 to 10; 40 and 41 belong to each other. */
  NSDictionary *owners = @{ @30: @20, @20: @10, @40: @41, @41: @40, @50: @50 };
  unsigned long (^ownerOf)(unsigned long) = ^unsigned long (unsigned long w) {
    return [[owners objectForKey: @(w)] unsignedLongValue];
  };
  BOOL (^only10)(unsigned long) = ^BOOL (unsigned long w) { return w == 10; };
  BOOL (^only20)(unsigned long) = ^BOOL (unsigned long w) { return w == 20; };
  BOOL (^none)(unsigned long) = ^BOOL (unsigned long w) { return NO; };

  START_SET("the owner whose menus a dialog shows")
    PASS(MenuTransientOwnerWithMenu(30, 4, ownerOf, only20) == 20,
         "the window the dialog belongs to");
    PASS(MenuTransientOwnerWithMenu(30, 4, ownerOf, only10) == 10,
         "the window its owner belongs to when the owner has no menus");
    PASS(MenuTransientOwnerWithMenu(30, 1, ownerOf, only10) == 0,
         "no further than asked");
    PASS(MenuTransientOwnerWithMenu(30, 4, ownerOf, none) == 0,
         "none when no owner has menus");
    PASS(MenuTransientOwnerWithMenu(10, 4, ownerOf, only10) == 0,
         "none for a window that belongs to no other");
    PASS(MenuTransientOwnerWithMenu(40, 8, ownerOf, none) == 0,
         "owners that belong to each other end the walk");
    PASS(MenuTransientOwnerWithMenu(50, 4, ownerOf, ^BOOL (unsigned long w) { return YES; }) == 0,
         "a window that names itself is not its own owner");
    PASS(MenuTransientOwnerWithMenu(0, 4, ownerOf, only10) == 0,
         "none for no window");
  END_SET("the owner whose menus a dialog shows")

  START_SET("WM_TRANSIENT_FOR on the X server")
    Display *display = XOpenDisplay(NULL);
    if (display == NULL)
      {
        SKIP("no X display to make windows on")
      }
    Window root = DefaultRootWindow(display);
    Window main = XCreateSimpleWindow(display, root, 0, 0, 10, 10, 0, 0, 0);
    Window dialog = XCreateSimpleWindow(display, root, 0, 0, 10, 10, 0, 0, 0);
    Window wholeProgram = XCreateSimpleWindow(display, root, 0, 0, 10, 10, 0, 0, 0);
    XSetTransientForHint(display, dialog, main);
    XSetTransientForHint(display, wholeProgram, root);
    XSync(display, False);
    PASS(MenuTransientOwnerOfWindow(display, dialog) == main,
         "the window a dialog is transient for");
    PASS(MenuTransientOwnerOfWindow(display, main) == 0,
         "none for a window transient for no other");
    PASS(MenuTransientOwnerOfWindow(display, wholeProgram) == 0,
         "none for a dialog transient for the root window");
    PASS(MenuTransientOwnerOfWindow(NULL, dialog) == 0,
         "none without a display");
    XDestroyWindow(display, wholeProgram);
    XDestroyWindow(display, dialog);
    XDestroyWindow(display, main);
    XCloseDisplay(display);
  END_SET("WM_TRANSIENT_FOR on the X server")

  [pool release];
  return 0;
}
