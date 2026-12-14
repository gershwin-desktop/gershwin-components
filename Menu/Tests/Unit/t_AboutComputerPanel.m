/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* About This Computer closes with Command-W, as other windows do.  Menu has
   no File menu whose Close Window item would give it that key, so the window
   has to answer it itself.  Needs a display: run under xvfb-run. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AboutComputerPanel.h"
#import "GSTestPlainTheme.h"

static NSEvent *KeyEvent(NSWindow *window, NSString *key, NSUInteger modifiers)
{
  return [NSEvent keyEventWithType:NSKeyDown
                          location:NSZeroPoint
                     modifierFlags:modifiers
                         timestamp:0
                      windowNumber:[window windowNumber]
                           context:nil
                        characters:key
       charactersIgnoringModifiers:key
                         isARepeat:NO
                           keyCode:0];
}

static NSWindow *AboutWindow(void)
{
  NSEnumerator *e = [[NSApp windows] objectEnumerator];
  NSWindow *window;

  while ((window = [e nextObject]) != nil) {
    if ([[window title] isEqualToString:@"About This Computer"])
      return window;
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [[NSAutoreleasePool alloc] init];
  NSWindow *window;

  START_SET("About This Computer closes with Command-W")
  if (getenv("DISPLAY") == NULL)
    SKIP("no DISPLAY: the panel is a real window, run under xvfb-run")
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  [[AboutComputerPanelController sharedController] showPanel:nil];
  window = AboutWindow();
  PASS(window != nil && [window isVisible], "the panel is open");

  PASS([window performKeyEquivalent:KeyEvent(window, @"w", 0)] == NO && [window isVisible],
       "a plain w leaves it open");
  PASS([window performKeyEquivalent:KeyEvent(window, @"W", NSCommandKeyMask | NSShiftKeyMask)]
           == NO
         && [window isVisible],
       "Command-Shift-W is not Close Window");
  PASS([window performKeyEquivalent:KeyEvent(window, @"w", NSCommandKeyMask)] && ![window isVisible],
       "Command-W closes it");

  [[AboutComputerPanelController sharedController] showPanel:nil];
  PASS([window isVisible], "and it opens again afterwards");
  END_SET("About This Computer closes with Command-W")

  [arp release];
  return 0;
}
