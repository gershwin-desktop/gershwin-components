/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Menu pane lists the menu extras installed in the system, local and
   user directories, shows those Menu has on as ticked and changes only its
   own keys in Menu's settings.  The extras are written here as bundles with
   the Info-gnustep.plist they install. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuControllerPrefPane.h"

static void MakeExtra(NSString *dir, NSString *file, NSDictionary *info)
{
  NSString *resources = [[dir stringByAppendingPathComponent: file]
                          stringByAppendingPathComponent: @"Resources"];
  [[NSFileManager defaultManager] createDirectoryAtPath: resources withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  [info writeToFile: [resources stringByAppendingPathComponent: @"Info-gnustep.plist"] atomically: YES];
}

static NSArray *Values(NSArray *extras, NSString *key)
{
  NSMutableArray *values = [NSMutableArray array];
  for (NSDictionary *extra in extras)
    {
      [values addObject: [extra objectForKey: key]];
    }
  return values;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_MenuExtrasList.%d", getpid()]];
  NSString *system = [root stringByAppendingPathComponent: @"System/MenuExtras"];
  NSString *user = [root stringByAppendingPathComponent: @"User/MenuExtras"];
  NSString *missing = [root stringByAppendingPathComponent: @"Local/MenuExtras"];
  NSArray *extras;

  MakeExtra(system, @"Clock.gsmenuextra",
            @{@"CFBundleIdentifier": @"org.example.clock", @"CFBundleName": @"Clock",
              @"GSMenuExtraPriority": @10});
  MakeExtra(system, @"Sound.bundle",
            @{@"CFBundleIdentifier": @"org.example.sound", @"CFBundleName": @"Sound",
              @"CFBundleDisplayName": @"Volume", @"GSMenuExtraPriority": @50});
  MakeExtra(system, @"Battery.gsmenuextra",
            @{@"CFBundleIdentifier": @"org.example.battery", @"CFBundleName": @"Battery",
              @"GSMenuExtraPriority": @50});
  MakeExtra(system, @"Keyboard.gsmenuextra", @{@"CFBundleName": @"Keyboard"});
  MakeExtra(system, @"Plain.GSMenuExtra", @{@"CFBundleIdentifier": @"org.example.plain"});
  MakeExtra(system, @"NotAnExtra.app", @{@"CFBundleIdentifier": @"org.example.app", @"CFBundleName": @"App"});
  MakeExtra(system, @"Empty.gsmenuextra", @{});
  [@"not a directory" writeToFile: [system stringByAppendingPathComponent: @"Stray.bundle"]
                       atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  MakeExtra(user, @"MyClock.gsmenuextra",
            @{@"CFBundleIdentifier": @"org.example.clock", @"CFBundleName": @"Another Clock",
              @"GSMenuExtraPriority": @99});
  MakeExtra(user, @"Weather.gsmenuextra",
            @{@"CFBundleIdentifier": @"org.example.weather", @"CFBundleName": @"Weather"});

  /* Outside the sets, whose pools would release the list after the first. */
  extras = [MenuControllerPrefPane extrasInDirectories: @[system, missing, user]];
  START_SET("the installed extras")
  PASS_EQUAL(Values(extras, @"identifier"),
             (@[@"Keyboard", @"org.example.plain", @"org.example.weather",
                @"org.example.battery", @"org.example.sound", @"org.example.clock"]),
             "every extra once, highest priority first, then by name");
  PASS_EQUAL(Values(extras, @"name"),
             (@[@"Keyboard", @"Plain", @"Weather", @"Battery", @"Volume", @"Clock"]),
             "the display name wins over the bundle name, the file name comes last");
  PASS_EQUAL([[extras lastObject] objectForKey: @"priority"], @10,
             "the system copy of an extra wins over a user copy");
  PASS_EQUAL([[extras objectAtIndex: 0] objectForKey: @"priority"], @100,
             "an extra without priority gets 100");
  PASS([[MenuControllerPrefPane extrasInDirectories: @[missing]] count] == 0,
       "a missing directory holds no extras");
  END_SET("the installed extras")

  START_SET("which extras are on")
  NSDictionary *map = [MenuControllerPrefPane enabledMapForSaved: nil extras: extras];
  PASS([map count] == [extras count], "without a saved list every extra is on");
  map = [MenuControllerPrefPane enabledMapForSaved: @"garbage" extras: extras];
  PASS([map count] == [extras count], "a saved value that is no list counts as none saved");
  map = [MenuControllerPrefPane enabledMapForSaved: (@[@"org.example.clock", @42, @"org.example.gone"])
                                            extras: extras];
  PASS([[map objectForKey: @"org.example.clock"] boolValue], "a saved extra is on");
  PASS([map objectForKey: @"org.example.sound"] == nil, "an extra not saved is off");
  PASS([map count] == 2, "what is no name is skipped");
  map = [MenuControllerPrefPane enabledMapForSaved: @[] extras: extras];
  PASS([map count] == 0, "an empty saved list means every extra is off, as in Menu");
  END_SET("which extras are on")

  START_SET("Menu's settings")
  NSDictionary *domain = @{@"GSMenuExtraEnabled": @[@"a"], @"GSMenuExtraOrder": @[@"b", @"a"],
                           @"MenuBarHeight": @24};
  NSDictionary *saved = [MenuControllerPrefPane menuDomain: domain
                                               withEnabled: @[@"org.example.sound"]];
  PASS_EQUAL([saved objectForKey: @"GSMenuExtraEnabled"], @[@"org.example.sound"], "the enabled list is replaced");
  PASS_EQUAL([saved objectForKey: @"GSMenuExtraOrder"], @[@"org.example.sound"], "the order follows it");
  PASS_EQUAL([saved objectForKey: @"MenuBarHeight"], @24, "Menu's other settings stay");
  saved = [MenuControllerPrefPane menuDomain: nil withEnabled: @[]];
  PASS_EQUAL([saved objectForKey: @"GSMenuExtraEnabled"], @[], "a first save writes the list");
  END_SET("Menu's settings")

  [fm removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
