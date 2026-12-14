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
    PASS_EQUAL([running objectForKey: BEStatusKey], @"Running", "said in words");
    PASS_EQUAL([running objectForKey: BEMountPointKey], @"/", "its mount point is the root");
    NSDictionary *next = [rows objectAtIndex: 1];
    PASS_EQUAL([next objectForKey: BEStatusKey], @"Starts next", "R marks the next startup");
    PASS_EQUAL([next objectForKey: BESizeKey], @"340M", "the space it uses");
    PASS_EQUAL([next objectForKey: BECreatedKey], @"2026-12-01 09:00", "when it was made");
    NSDictionary *old = [rows objectAtIndex: 2];
    PASS_EQUAL([old objectForKey: BEMountPointKey], @"", "a dash means not mounted");
    PASS_EQUAL([old objectForKey: BEStatusKey], @"", "neither running nor next");
  END_SET("rows")

  START_SET("both")
    NSArray *rows = BEParseBectlList(@"default\tNR\t/\t1G\t2026-01-01 00:00");
    PASS_EQUAL([[rows lastObject] objectForKey: BEStatusKey], @"Running, starts next",
               "a line without a final newline is read too");
    PASS([BEParseBectlList(@"") count] == 0, "no output, no rows");
  END_SET("both")

  /* bectl list -H on a NextBSD install after two updates and a boot
     environment someone made by hand; the 27.0.0-193 update was started
     once with bectl activate -t. */
  START_SET("NextBSD")
    NSString *nextbsd = @"27.0.0-191\t-\t-\t1.9G\t2026-11-20 08:02\n"
                        @"27.0.0-192\tNR\t/\t2.0G\t2026-12-01 07:55\n"
                        @"27.0.0-193\tT\t-\t420M\t2026-12-12 21:40\n"
                        @"before-change\t-\t-\t12M\t2026-12-05 10:10\n";
    NSArray *rows = BEParseBectlList(nextbsd);
    PASS([rows count] == 4, "four boot environments");
    NSDictionary *usual = [rows objectAtIndex: 1];
    PASS_EQUAL([usual objectForKey: BEStatusKey], @"Running, usual startup",
               "while another starts once, R is only the usual startup");
    PASS([[usual objectForKey: BENextKey] boolValue], "it still is the one bectl activated");
    NSDictionary *once = [rows objectAtIndex: 2];
    PASS([[once objectForKey: BEOnceKey] boolValue], "T marks the one that starts once");
    PASS(![[once objectForKey: BENextKey] boolValue], "starting once does not make it the usual one");
    PASS_EQUAL([once objectForKey: BEStatusKey], @"Starts next, once", "said in words");
    PASS_EQUAL([once objectForKey: BEMadeByKey], @"NextBSD", "named after a build: NextBSD made it");
    PASS_EQUAL([[rows objectAtIndex: 3] objectForKey: BEMadeByKey], @"",
               "a name someone chose is not NextBSD's");
    PASS_EQUAL([[rows objectAtIndex: 0] objectForKey: BEStatusKey], @"", "an older version neither runs nor starts");
  END_SET("NextBSD")

  START_SET("names NextBSD made")
    PASS(BEIsNextBSDVersionName(@"27.0.0-192"), "version and build");
    PASS(BEIsNextBSDVersionName(@"27.0.0-192-2"), "the same build installed twice");
    PASS(BEIsNextBSDVersionName(@"default"), "installs before the build names");
    PASS(BEIsNextBSDVersionName(@"NextBSD-27.0.0-187"), "install-over's older form");
    PASS(!BEIsNextBSDVersionName(@"updating"), "an update still in progress has no version yet");
    PASS(!BEIsNextBSDVersionName(@"27.0.0-192-test"), "a name someone extended");
    PASS(!BEIsNextBSDVersionName(@"my-27.0.0-192"), "the whole name has to match");
    PASS(!BEIsNextBSDVersionName(@"27.0-192"), "three version components");
    PASS(!BEIsNextBSDVersionName(nil), "no name");
  END_SET("names NextBSD made")

  [arp release];
  return 0;
}
