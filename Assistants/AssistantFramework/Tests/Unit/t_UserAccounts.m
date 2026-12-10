/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_UserAccounts.m - the account step runs the Directory Services tool
 * itself when the assistant is root and through sudo otherwise, with the
 * arguments passed on unchanged.  Headless; nothing is run. */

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

  [arp release];
  return 0;
}
