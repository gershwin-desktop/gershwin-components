/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The space bar in the player's windows.  Needs a private DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SLPlayerWindow.h"

@interface Target : NSObject
{
@public
  int calls;
}
- (void)playPause:(id)sender;
@end

@implementation Target
- (void)playPause:(id)sender
{
  calls++;
}
@end

static NSEvent *key(NSWindow *w, NSString *c, NSUInteger flags)
{
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint
                     modifierFlags: flags timestamp: 0
                      windowNumber: [w windowNumber] context: nil
                        characters: c charactersIgnoringModifiers: c
                         isARepeat: NO keyCode: 0];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  SLPlayerWindow *w = [[SLPlayerWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 200, 100)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered defer: NO];
  Target *t = [Target new];
  NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)];
  NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 40, 80, 24)];

  [[w contentView] addSubview: button];
  [[w contentView] addSubview: field];
  [w setPlayPauseTarget: t];
  [w makeKeyAndOrderFront: nil];
  /* Ordering it front puts the focus into the text field */
  [w makeFirstResponder: w];

  [w sendEvent: key(w, @" ", 0)];
  PASS(t->calls == 1, "space plays or pauses");
  [w makeFirstResponder: button];
  [w sendEvent: key(w, @" ", 0)];
  PASS(t->calls == 2, "also with a control in focus");
  [w sendEvent: key(w, @" ", NSCommandKeyMask)];
  [w sendEvent: key(w, @"a", 0)];
  PASS(t->calls == 2, "other keys are left alone");
  [field selectText: nil];
  [w sendEvent: key(w, @" ", 0)];
  PASS(t->calls == 2 && [[field stringValue] isEqualToString: @" "],
       "space is typed into a text field");

  [arp release];
  return 0;
}
