/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SPCatalog.h"

static NSString *
target(NSArray *args)
{
  return SPTargetFromArguments(args);
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *expected = [NSDictionary dictionaryWithObjectsAndKeys:
    @"Personal", @"Desktop Background", @"Personal", @"Dock",
    @"Personal", @"Themes", @"Personal", @"Appearance",
    @"System", @"Date and Time", @"System", @"Defaults",
    @"Network", @"Internet", @"Other", @"Indexing",
    @"Other", @"Kaleidoscope", @"Hardware", @"Keyboard",
    @"Network", @"Bluetooth", nil];
  NSString *label;
  NSArray *order;

  for (label in expected)
    {
      PASS_EQUAL(SPCategoryFor(label, nil), [expected objectForKey: label],
        "category of %s", [label UTF8String]);
    }
  PASS_EQUAL(SPCategoryFor(@"Dock", @"Hardware"), @"Hardware",
    "a declared category wins");

  order = SPOrderCategories([NSArray arrayWithObjects: @"Zeta", @"Other",
    @"System", @"Personal", @"System", nil]);
  PASS_EQUAL(order, ([NSArray arrayWithObjects: @"Personal", @"System",
    @"Other", @"Zeta", nil]), "known categories first, custom ones last");

  PASS_EQUAL(target(([NSArray arrayWithObjects: @"app", @"Sound", nil])),
    @"Sound", "the first plain argument is the target");
  PASS_EQUAL(target(([NSArray arrayWithObjects: @"app", @"-GSScaleFactor",
    @"2", @"Dock", nil])), @"Dock", "option values are not targets");
  PASS_EQUAL(target(([NSArray arrayWithObjects: @"app", @"-GSFilePath",
    @"/x/Dock.prefPane", nil])), @"/x/Dock.prefPane",
    "a file to open is a target");
  PASS(target([NSArray arrayWithObject: @"app"]) == nil, "no target");

  PASS(SPTargetMatches(@"Sound", @"a.b", @"/L/Sound.prefPane"),
    "bundle name");
  PASS(SPTargetMatches(@"a.b", @"a.b", @"/L/Sound.prefPane"), "identifier");
  PASS(SPTargetMatches(@"/L/Sound.prefPane", @"a.b", @"/L/Sound.prefPane"),
    "full path");
  PASS(!SPTargetMatches(@"sound", @"a.b", @"/L/Sound.prefPane"),
    "names are case sensitive");
  PASS(SPTargetMatches(@"ModifierKeys", @"a.b", @"/L/Keyboard.prefPane"),
    "the removed Modifier Keys pane opens Keyboard");

  PASS(SPLabelMatches(@"Desktop Background", @"back"), "substring search");
  PASS(SPLabelMatches(@"Dock", @""), "empty search matches all");
  PASS(!SPLabelMatches(@"Dock", @"sound"), "no match");

  [pool release];
  return 0;
}
