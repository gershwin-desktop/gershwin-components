/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_UserAccounts.m - the account step runs the Directory Services tool
 * itself when the assistant is root and through sudo otherwise, with the
 * arguments passed on unchanged, and writes the chosen languages as the
 * new user.  Headless; nothing is run. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSAccountCreationStep.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *args = @[@"user", @"add", @"jo", @"--realname", @"Jo Doe", @"--admin"];

  START_SET("command")
    PASS_EQUAL([GSUserAccounts commandWithArguments: args asRoot: YES],
               ([@[@"/System/Library/Tools/dscli"] arrayByAddingObjectsFromArray: args]),
               "as root the tool runs directly");
    PASS_EQUAL([GSUserAccounts commandWithArguments: args asRoot: NO],
               ([@[@"sudo", @"-A", @"-E", @"/System/Library/Tools/dscli"] arrayByAddingObjectsFromArray: args]),
               "otherwise through sudo with the graphical password prompt");
  END_SET("command")

  START_SET("languages")
    NSArray *languages = @[@"German", @"English"];
    PASS_EQUAL([GSUserAccounts commandSettingLanguages: languages forUser: @"jo"],
               (@[@"sudo", @"-A", @"-H", @"-u", @"jo", @"/System/Library/Tools/defaults",
                  @"write", @"NSGlobalDomain", @"NSLanguages", @"(German, English)"]),
               "the languages are written as the new user, into their home");
  END_SET("languages")

  [arp release];
  return 0;
}
