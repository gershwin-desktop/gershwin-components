/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_KeyboardManager.m - a layout the user picks is the one saved, the
 * saving runs the application again (through sudo unless root), and the
 * layouts offered are the ones the login window knows a language for.
 * Headless; nothing is written and no X server is touched. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "KeyboardManager.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("choice")
    KeyboardManager *manager = [[KeyboardManager new] autorelease];
    [manager chooseLayout: @"de" variant: nil];
    PASS_EQUAL([manager layout], @"de", "the chosen layout is recorded");
    PASS_EQUAL([manager variant], @"", "no variant is recorded as empty");
    [manager chooseLayout: @"de" variant: @"nodeadkeys"];
    PASS_EQUAL([manager variant], @"nodeadkeys", "a variant is recorded");
  END_SET("choice")

  START_SET("save command")
    NSString *exe = [[NSBundle mainBundle] executablePath];
    PASS_EQUAL([KeyboardManager commandSavingLayout: @"fr" variant: nil asRoot: YES],
               (@[exe, @"--save-keyboard-layout", @"fr", @""]),
               "as root the application saves the layout itself");
    PASS_EQUAL([KeyboardManager commandSavingLayout: @"fr" variant: @"oss" asRoot: NO],
               (@[@"sudo", @"-A", @"-E", exe, @"--save-keyboard-layout", @"fr", @"oss"]),
               "otherwise through sudo with the graphical password prompt");
    const char *other[] = {"SetupAssistant", "-NSOpen", "x", "y"};
    PASS(KeyboardManagerSaveLayoutMain(4, other) == -1,
         "other arguments leave main() to start the application");
    const char *none[] = {"SetupAssistant"};
    PASS(KeyboardManagerSaveLayoutMain(1, none) == -1,
         "no arguments leave main() to start the application");
  END_SET("save command")

  START_SET("layouts")
    NSDictionary *locales = [KeyboardManager localesByLayout];
    PASS_EQUAL([locales objectForKey: @"de"], @"de_DE.UTF-8", "German maps to its locale");
    PASS_EQUAL([locales objectForKey: @"us"], @"en_US.UTF-8", "US English maps to its locale");
    PASS([locales objectForKey: @"xx"] == nil, "unknown layouts are not offered");
  END_SET("layouts")

  [arp release];
  return 0;
}
