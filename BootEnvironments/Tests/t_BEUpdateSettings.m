/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_BEUpdateSettings.m - the pane reads and writes how many versions
 * NextBSD keeps after an update the way bootenv-update reads it.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BEUpdateSettings.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("reading")
    PASS(BEKeptVersionsFromConf(nil) == 3, "no file keeps 3");
    PASS(BEKeptVersionsFromConf(@"# nothing set\n") == 3, "no keep line keeps 3");
    PASS(BEKeptVersionsFromConf(@"keep=5\n") == 5, "keep=5");
    PASS(BEKeptVersionsFromConf(@"  keep = 10  # versions\n") == 10, "blanks and a comment after it");
    PASS(BEKeptVersionsFromConf(@"keep=5\nkeep=2\n") == 2, "the last keep line counts");
    PASS(BEKeptVersionsFromConf(@"keep=1\n") == 2, "never fewer than 2");
    PASS(BEKeptVersionsFromConf(@"keep=many\n") == 3, "a line without a number does not count");
    PASS(BEKeptVersionsFromConf(@"keeper=7\n") == 3, "only the keep key");
  END_SET("reading")

  START_SET("writing")
    PASS_EQUAL(BEConfWithKeptVersions(nil, 5), @"keep=5\n", "a new file holds just the setting");
    PASS_EQUAL(BEConfWithKeptVersions(@"# NextBSD updates\nkeep=3\nother=1\n", 10),
               @"# NextBSD updates\nother=1\nkeep=10\n", "other lines stay");
    PASS_EQUAL(BEConfWithKeptVersions(@"keep=3\n keep = 4\n", 2), @"keep=2\n",
               "every old keep line goes, so the new one is the one that counts");
    PASS(BEKeptVersionsFromConf(BEConfWithKeptVersions(@"keep=10", 5)) == 5, "read back");
  END_SET("writing")

  START_SET("choices")
    PASS_EQUAL(BEKeptVersionChoices(), (@[@2, @3, @5, @10]), "2, 3, 5 or 10 as in NextBSD's Update");
  END_SET("choices")

  [arp release];
  return 0;
}
