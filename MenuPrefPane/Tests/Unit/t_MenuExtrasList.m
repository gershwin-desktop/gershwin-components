/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Menu pane lists the status items (the menu bar items) installed in
   the system, local and user StatusItems folders, shows those Menu shows
   as ticked by their "StatusItem Visible" keys, changes only the key of
   the item ticked or unticked in Menu's settings, and says so in English,
   German and Japanese.  The items are written here as bundles with the
   Info-gnustep.plist they install. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuControllerPrefPane.h"

static void MakeItem(NSString *dir, NSString *file, NSDictionary *info)
{
  NSString *resources = [[dir stringByAppendingPathComponent: file]
                          stringByAppendingPathComponent: @"Resources"];
  [[NSFileManager defaultManager] createDirectoryAtPath: resources withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  [info writeToFile: [resources stringByAppendingPathComponent: @"Info-gnustep.plist"] atomically: YES];
}

static NSArray *Values(NSArray *items, NSString *key)
{
  NSMutableArray *values = [NSMutableArray array];
  for (NSDictionary *item in items)
    {
      [values addObject: [item objectForKey: key]];
    }
  return values;
}

/* The pane's own strings for a language, read from the source tree. */
static NSDictionary *Strings(NSString *language)
{
  NSString *path = [NSString stringWithFormat: @"../../%@.lproj/Localizable.strings", language];
  return [[NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL]
           propertyListFromStringsFileFormat];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_MenuExtrasList.%d", getpid()]];
  NSString *system = [root stringByAppendingPathComponent: @"System/StatusItems"];
  NSString *user = [root stringByAppendingPathComponent: @"User/StatusItems"];
  NSString *missing = [root stringByAppendingPathComponent: @"Local/StatusItems"];
  NSArray *items;

  MakeItem(system, @"Clock.bundle",
           @{@"CFBundleIdentifier": @"org.example.clock", @"CFBundleName": @"Clock",
             @"GSMenuExtraPriority": @10});
  MakeItem(system, @"Sound.bundle",
           @{@"CFBundleIdentifier": @"org.example.sound", @"CFBundleName": @"Sound",
             @"CFBundleDisplayName": @"Volume", @"GSMenuExtraPriority": @50});
  MakeItem(system, @"Battery.bundle",
           @{@"CFBundleIdentifier": @"org.example.battery", @"CFBundleName": @"Battery",
             @"GSMenuExtraPriority": @50});
  MakeItem(system, @"Keyboard.bundle", @{@"CFBundleName": @"Keyboard"});
  MakeItem(system, @"Plain.Bundle", @{@"CFBundleIdentifier": @"org.example.plain"});
  MakeItem(system, @"NotAnItem.app", @{@"CFBundleIdentifier": @"org.example.app", @"CFBundleName": @"App"});
  MakeItem(system, @"Old.gsmenuextra", @{@"CFBundleIdentifier": @"org.example.old", @"CFBundleName": @"Old"});
  MakeItem(system, @"Empty.bundle", @{});
  [@"not a directory" writeToFile: [system stringByAppendingPathComponent: @"Stray.bundle"]
                       atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  MakeItem(user, @"MyClock.bundle",
           @{@"CFBundleIdentifier": @"org.example.clock", @"CFBundleName": @"Another Clock",
             @"GSMenuExtraPriority": @99});
  MakeItem(user, @"Weather.bundle",
           @{@"CFBundleIdentifier": @"org.example.weather", @"CFBundleName": @"Weather"});

  /* Outside the sets, whose pools would release the list after the first. */
  items = [MenuControllerPrefPane itemsInDirectories: @[system, missing, user]];
  START_SET("the installed status items")
  PASS_EQUAL(Values(items, @"identifier"),
             (@[@"Keyboard", @"org.example.plain", @"org.example.weather",
                @"org.example.battery", @"org.example.sound", @"org.example.clock"]),
             "every item once, highest priority first, then by name");
  PASS_EQUAL(Values(items, @"name"),
             (@[@"Keyboard", @"Plain", @"Weather", @"Battery", @"Volume", @"Clock"]),
             "the display name wins over the bundle name, the file name comes last");
  PASS_EQUAL([[items lastObject] objectForKey: @"priority"], @10,
             "the system copy of an item wins over a user copy");
  PASS_EQUAL([[items objectAtIndex: 0] objectForKey: @"priority"], @100,
             "an item without priority gets 100");
  PASS(![Values(items, @"identifier") containsObject: @"org.example.old"],
       "an old menu extra bundle is not listed");
  PASS([[MenuControllerPrefPane itemsInDirectories: @[missing]] count] == 0,
       "a missing directory holds no items");
  END_SET("the installed status items")

  START_SET("which items are shown")
  NSDictionary *map = [MenuControllerPrefPane shownMapForDomain: nil items: items];
  PASS([map count] == [items count] && ![[map allValues] containsObject: @NO],
       "without saved keys every item is shown");
  map = [MenuControllerPrefPane shownMapForDomain:
           (@{@"StatusItem Visible org.example.sound": @NO,
              @"StatusItem Visible org.example.clock": @YES,
              @"StatusItem Visible org.example.weather": @"NO",
              @"StatusItem Visible Keyboard": @[],
              @"StatusItem Visible org.example.gone": @NO,
              @"GSMenuExtraEnabled": @[]})
                                                    items: items];
  PASS([[map objectForKey: @"org.example.sound"] isEqual: @NO], "an item saved as hidden is unticked");
  PASS([[map objectForKey: @"org.example.clock"] isEqual: @YES], "an item saved as shown is ticked");
  PASS([[map objectForKey: @"org.example.weather"] isEqual: @NO], "a saved NO as text counts too");
  PASS([[map objectForKey: @"Keyboard"] isEqual: @YES], "a saved value that is no choice shows the item");
  PASS([[map objectForKey: @"org.example.battery"] isEqual: @YES],
       "the old menu extras' list no longer hides anything");
  PASS([map count] == [items count], "only installed items are in the map");
  END_SET("which items are shown")

  START_SET("Menu's settings")
  NSDictionary *domain = @{@"StatusItem Visible org.example.sound": @YES,
                           @"StatusItem Position org.example.sound": @3,
                           @"GSMenuExtraEnabled": @[@"a"], @"MenuBarHeight": @24};
  NSDictionary *saved = [MenuControllerPrefPane menuDomain: domain
                                                  withItem: @"org.example.sound" shown: NO];
  PASS_EQUAL([saved objectForKey: @"StatusItem Visible org.example.sound"], @NO,
             "unticking saves the item as hidden");
  PASS_EQUAL([saved objectForKey: @"StatusItem Position org.example.sound"], @3,
             "its place stays");
  PASS_EQUAL([saved objectForKey: @"MenuBarHeight"], @24, "Menu's other settings stay");
  PASS_EQUAL([saved objectForKey: @"GSMenuExtraEnabled"], @[@"a"], "the old list is left alone");
  PASS([saved count] == [domain count], "nothing else is added");
  saved = [MenuControllerPrefPane menuDomain: nil withItem: @"org.example.clock" shown: YES];
  PASS_EQUAL(saved, (@{@"StatusItem Visible org.example.clock": @YES}),
             "a first save writes the one key");
  END_SET("Menu's settings")

  START_SET("the pane's words")
  NSDictionary *english = Strings(@"English");
  PASS_EQUAL([english objectForKey: @"Menu Bar Items"], @"Menu Bar Items",
             "English names the list Menu Bar Items");
  PASS_EQUAL([Strings(@"German") objectForKey: @"Menu Bar Items"],
             @"Men\u00FCleistensymbole", "German names it Menueleistensymbole");
  PASS([[Strings(@"Japanese") objectForKey: @"Menu Bar Items"] length] > 0,
       "Japanese names it too");
  BOOL extraLeft = NO;
  BOOL complete = YES;
  for (NSString *language in @[@"English", @"German", @"Japanese"])
    {
      NSDictionary *strings = Strings(language);
      extraLeft = extraLeft || [strings objectForKey: @"Extra"] != nil;
      complete = complete && [[strings allKeys] count] == [[english allKeys] count];
    }
  PASS([english count] > 0 && !extraLeft, "no language still says Extra");
  PASS(complete, "every language has every string");
  END_SET("the pane's words")

  [fm removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
