/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The windows of a connection: shown once it is up, and still there after
   closing for whoever holds them. Needs DISPLAY set to a private X server. */

#import <AppKit/AppKit.h>
#include <unistd.h>
#import "Testing.h"
#import "RDPWindow.h"
#import "VNCWindow.h"

static void checkWindow(NSWindow *window, const char *name, void (*connected)(NSWindow *))
{
  PASS([window isVisible] == NO, "%s is hidden before it is connected", name);
  connected(window);
  PASS([window isVisible] == YES, "%s is shown once it is connected", name);
  PASS([window isReleasedWhenClosed] == NO,
       "%s leaves releasing it on close to its owner", name);

  // Without an end the alarm ends the test
  alarm(10);
  [window resignKeyWindow];
  alarm(0);
  PASS(YES, "%s can lose the keyboard before any key was pressed", name);
}

static void rdpConnected(NSWindow *window)
{
  [(RDPWindow *)window rdpClient: nil didConnect: YES];
}

static void vncConnected(NSWindow *window)
{
  [(VNCWindow *)window vncClient: nil didConnect: YES];
}

int main(void)
{
  START_SET("connection windows")
    NSRect frame = NSMakeRect(0, 0, 640, 480);
    [NSApplication sharedApplication];

    checkWindow([[RDPWindow alloc] initWithContentRect: frame
                                              hostname: @"rdp.example.com"
                                                  port: 3389
                                              username: nil
                                              password: nil],
                "the RDP window", rdpConnected);
    checkWindow([[VNCWindow alloc] initWithContentRect: frame
                                              hostname: @"vnc.example.com"
                                                  port: 5900
                                              username: nil
                                              password: nil],
                "the VNC window", vncConnected);
  END_SET("connection windows")
  return 0;
}
