/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* When an application's cached menu is shown again, the importer registers
   the shortcuts of its items once more.  Menu's own system menu sits in that
   same menu tree; picking its items too handed Force Quit (Cmd-Shift-Esc) to
   the application's D-Bus handler, so neither the menu item nor the shortcut
   opened the panel any more.  Setting an item up again must not wrap its
   D-Bus details in the earlier ones either.  Headless: no display needed. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../../MenuShortcutItems.m"

@interface ImportedHandler : NSObject
@end
@implementation ImportedHandler
@end

@interface ForceQuitController : NSObject
@end
@implementation ForceQuitController
@end

/* Stand-ins answering what the walk asks of NSMenuItem and NSMenu: real
   submenus make menu windows, which would need a display. */
@interface Item : NSObject
@property (retain) id target;
@property (copy) NSString *keyEquivalent;
@property (retain) id submenu;
@end
@implementation Item
- (BOOL)hasSubmenu { return self.submenu != nil; }
@end

@interface Menu : NSObject
@property (retain) NSMutableArray *itemArray;
@end
@implementation Menu
- (id)init { if ((self = [super init])) { self.itemArray = [NSMutableArray array]; } return self; }
- (void)addItem:(Item *)i { [self.itemArray addObject: i]; }
@end

static Item *item(id target, NSString *key, Menu *submenu)
{
  Item *i = [[Item new] autorelease];
  i.target = target;
  i.keyEquivalent = key;
  i.submenu = submenu;
  return i;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  static NSString * const suiteName = @"shortcut re-registration of imported menus";
  ForceQuitController *forceQuit = [[ForceQuitController new] autorelease];

  /* The application's menu as Menu shows it: the system submenu first,
     then the imported File menu. */
  Menu *app = [[Menu new] autorelease];
  Menu *system = [[Menu new] autorelease];
  Item *forceQuitItem = item(forceQuit, @"\033", nil);
  [system addItem: forceQuitItem];
  [app addItem: item(nil, @"", system)];

  Menu *file = [[Menu new] autorelease];
  Item *save = item([ImportedHandler class], @"s", nil);
  Item *revert = item([ImportedHandler class], @"", nil);
  Menu *recent = [[Menu new] autorelease];
  Item *clear = item([ImportedHandler class], @"k", nil);
  [recent addItem: clear];
  [file addItem: save];
  [file addItem: revert];
  [file addItem: item(nil, @"", recent)];
  [app addItem: item(nil, @"", file)];

  NSArray *found = MenuItemsWithShortcutsHandledBy([app itemArray], [ImportedHandler class]);

  PASS(![found containsObject: forceQuitItem],
       "Menu's own Force Quit item is left alone");
  PASS([found containsObject: save],
       "an imported item with a shortcut is registered again");
  PASS([found containsObject: clear],
       "an imported item deep in a submenu is registered again");
  PASS(![found containsObject: revert],
       "an imported item without a shortcut is skipped");
  /* suiteName must really be used: with the gnustep-2.0 ABI every other
     literal here is a short tagged string, and a string the compiler can
     drop leaves this file without an __objc_constant_string section, which
     the final link needs at least one of. */
  PASS([found count] == 2, "%s: nothing else is picked (%lu)",
       [suiteName UTF8String], (unsigned long)[found count]);
  PASS([forceQuitItem target] == forceQuit,
       "walking the menu does not change any item");

  /* Every switch back to a cached D-Bus menu sets its items up again; the
     details must be replaced, never wrapped in the earlier ones, or Menu
     grows by a pair of dictionaries per item and switch. */
  id connection = [[NSObject new] autorelease];
  NSNumber *itemId = [NSNumber numberWithInt: 42];
  NSDictionary *first = MenuDBusItemRepresentedObject(itemId, @":1.42",
                                                      @"/MenuBar/1", connection);
  NSDictionary *info = [first objectForKey: MenuDBusInfoKey];
  PASS([[info objectForKey: @"itemId"] isEqual: itemId]
       && [[info objectForKey: @"serviceName"] isEqual: @":1.42"]
       && [[info objectForKey: @"objectPath"] isEqual: @"/MenuBar/1"]
       && [info objectForKey: @"dbusConnection"] == connection,
       "the first set-up keeps the parser's item id beside the details");

  NSDictionary *again = MenuDBusItemRepresentedObject(first, @":1.42",
                                                      @"/MenuBar/1", connection);
  PASS(again == first, "setting an item up again for the same menu changes nothing");

  id represented = first;
  for (int i = 0; i < 100; i++) {
    represented = MenuDBusItemRepresentedObject(represented, @":1.43",
                                                (i % 2) ? @"/MenuBar/2" : @"/MenuBar/3",
                                                connection);
  }
  info = [represented objectForKey: MenuDBusInfoKey];
  PASS([represented count] == 1 && [info count] == 4,
       "a hundred set-ups for other paths leave one level of details");
  PASS([[info objectForKey: @"itemId"] isEqual: itemId]
       && [[info objectForKey: @"objectPath"] isEqual: @"/MenuBar/2"],
       "the item id survives and the latest path is kept");

  NSDictionary *plain = MenuDBusItemRepresentedObject(nil, @":1.42",
                                                      @"/MenuBar/1", connection);
  PASS([[plain objectForKey: MenuDBusInfoKey] objectForKey: @"itemId"] == nil,
       "an item without an id gets none");

  (void)suiteName;
  [arp release];
  return 0;
}
