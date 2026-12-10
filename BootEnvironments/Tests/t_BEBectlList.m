/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_BEBectlList.m - the list shows the boot environments bectl reports,
 * with what is running, what starts next and what is mounted.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BEBectlList.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *output = @"default\tN\t/\t2.1G\t2026-11-02 10:14\n"
                     @"upgrade\tR\t/tmp/be_mount.Ab12\t340M\t2026-12-01 09:00\n"
                     @"old\t-\t-\t8K\t2026-01-05 18:30\n"
                     @"broken line\n\n";

  START_SET("rows")
    NSArray *rows = BEParseBectlList(output);
    PASS([rows count] == 3, "every complete line is a boot environment");
    NSDictionary *running = [rows objectAtIndex: 0];
    PASS_EQUAL([running objectForKey: BENameKey], @"default", "the name comes first");
    PASS([[running objectForKey: BERunningKey] boolValue], "N marks the running one");
    PASS(![[running objectForKey: BENextKey] boolValue], "without R it does not start next");
    PASS_EQUAL([running objectForKey: BEStatusKey], @"Active Now", "said in words");
    PASS_EQUAL([running objectForKey: BEMountPointKey], @"/", "its mount point is the root");
    NSDictionary *next = [rows objectAtIndex: 1];
    PASS_EQUAL([next objectForKey: BEStatusKey], @"Active on Restart", "R marks the next startup");
    PASS_EQUAL([next objectForKey: BESizeKey], @"340M", "the space it uses");
    PASS_EQUAL([next objectForKey: BECreatedKey], @"2026-12-01 09:00", "when it was made");
    NSDictionary *old = [rows objectAtIndex: 2];
    PASS_EQUAL([old objectForKey: BEMountPointKey], @"", "a dash means not mounted");
    PASS_EQUAL([old objectForKey: BEStatusKey], @"", "neither running nor next");
  END_SET("rows")

  START_SET("both")
    NSArray *rows = BEParseBectlList(@"default\tNR\t/\t1G\t2026-01-01 00:00");
    PASS_EQUAL([[rows lastObject] objectForKey: BEStatusKey], @"Active Now and on Restart",
               "a line without a final newline is read too");
    PASS([BEParseBectlList(@"") count] == 0, "no output, no rows");
  END_SET("both")

  [arp release];
  return 0;
}
