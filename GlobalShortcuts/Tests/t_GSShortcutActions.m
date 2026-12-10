/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_GSShortcutActions.m - the shortcut list names what the shipped
 * shortcuts do and leaves commands it does not know as typed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSShortcutActions.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  BOOL (^apps)(NSString *) = ^BOOL(NSString *name) {
    return [name isEqualToString: @"Screenshot"] || [name isEqualToString: @"Terminal"];
  };

  START_SET("shipped shortcuts")
    PASS_EQUAL(GSActionNameForCommand(@"Screenshot -s", apps), @"Save Picture of Screen",
               "the whole screen");
    PASS_EQUAL(GSActionNameForCommand(@"Screenshot -a", apps), @"Save Picture of Selected Area",
               "a selected area");
    PASS_EQUAL(GSActionNameForCommand(@"Screenshot --window", apps), @"Save Picture of Window",
               "the long form of a flag");
    PASS_EQUAL(GSActionNameForCommand(@"Screenshot", apps), @"Open Screenshot",
               "the application on its own opens it");
  END_SET("shipped shortcuts")

  START_SET("other commands")
    PASS_EQUAL(GSActionNameForCommand(@"  Terminal ", apps), @"Open Terminal",
               "spaces around an application name do not matter");
    PASS_EQUAL(GSActionNameForCommand(@"xterm", apps), @"xterm",
               "a program that is no application is shown as typed");
    PASS_EQUAL(GSActionNameForCommand(@"Screenshot -d 5", apps), @"Screenshot -d 5",
               "unknown arguments are shown as typed");
    PASS_EQUAL(GSActionNameForCommand(@"", apps), @"", "an empty command stays empty");
  END_SET("other commands")

  [arp release];
  return 0;
}
