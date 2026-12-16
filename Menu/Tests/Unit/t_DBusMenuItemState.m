/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Check and radio items of D-Bus menu programs (a View menu's Toolbar,
   a choice of zoom) carry their mark in toggle-type and toggle-state; the
   menu item made from them has to show it.  Headless: the items are made
   without a D-Bus connection, so the classes that would talk to the
   program are stand-ins here. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "DBusMenuParser.h"

/* DBusMenuParser.m refers to these; no test path reaches them, because an
   item without a connection gets no action and a leaf no submenu. */
@interface X11ShortcutManager : NSObject
@end
@implementation X11ShortcutManager
@end
@interface DBusMenuActionHandler : NSObject
@end
@implementation DBusMenuActionHandler
@end
@interface DBusSubmenuManager : NSObject
@end
@implementation DBusSubmenuManager
@end

static NSMenuItem *ItemWith(NSDictionary *properties)
{
  NSArray *layout = [NSArray arrayWithObjects: [NSNumber numberWithInt: 30],
                              properties, [NSArray array], nil];
  return [DBusMenuParser createMenuItemFromLayoutItem: layout
                                          serviceName: nil
                                           objectPath: nil
                                       dbusConnection: nil];
}

static NSInteger StateOf(NSString *toggleType, id toggleState)
{
  NSMutableDictionary *properties = [NSMutableDictionary dictionary];
  [properties setObject: @"Toolbar" forKey: @"label"];
  if (toggleType != nil)
    {
      [properties setObject: toggleType forKey: @"toggle-type"];
    }
  if (toggleState != nil)
    {
      [properties setObject: toggleState forKey: @"toggle-state"];
    }
  return [ItemWith(properties) state];
}

int main(void)
{
  /* NSMenuItem loads the theme, whose bundle would ask the session's Menu */
  GSTestUsePlainTheme();
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("toggle-type and toggle-state");

  NSNumber *on = [NSNumber numberWithInt: 1];
  NSNumber *off = [NSNumber numberWithInt: 0];
  NSNumber *mixed = [NSNumber numberWithInt: -1];

  PASS(StateOf(@"checkmark", on) == NSOnState, "a checked checkmark item is on");
  PASS(StateOf(@"checkmark", off) == NSOffState, "an unchecked checkmark item is off");
  PASS(StateOf(@"checkmark", mixed) == NSMixedState,
       "a checkmark item of state -1 is mixed");
  PASS(StateOf(@"radio", on) == NSOnState, "the chosen radio item is on");
  PASS(StateOf(@"radio", off) == NSOffState, "a radio item not chosen is off");
  PASS(StateOf(@"radio", mixed) == NSMixedState, "a radio item of state -1 is mixed");
  PASS(StateOf(nil, on) == NSOffState, "a toggle-state without toggle-type shows no mark");
  PASS(StateOf(@"", on) == NSOffState, "an empty toggle-type shows no mark");
  PASS(StateOf(@"checkmark", nil) == NSOffState,
       "a checkmark item without toggle-state is off");
  PASS(StateOf(@"checkmark", @"1") == NSOffState,
       "a toggle-state that is no number is off");
  PASS_EQUAL([ItemWith([NSDictionary dictionaryWithObjectsAndKeys:
                         @"_Toolbar", @"label", @"checkmark", @"toggle-type", on,
                         @"toggle-state", nil]) title],
             @"Toolbar", "a checked item keeps its title");

  END_SET("toggle-type and toggle-state");

  [pool release];
  return 0;
}
