/* t_ProgressBytes.m - ObjectTesting coverage for the wording of downloads.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BWProgressEstimate.h"

static NSString *bytes(long long done, long long total, NSTimeInterval seconds)
{
  return [BWProgressEstimate descriptionOfBytes: done ofTotal: total secondsRemaining: seconds];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("wording of downloads")
    PASS_EQUAL(bytes(12400000, 198216663, 30), @"12 MB of 198 MB downloaded - About 30 seconds",
               "amounts and the time left")
    PASS_EQUAL(bytes(12400000, 198216663, -1), @"12 MB of 198 MB downloaded",
               "the time is left out while unknown")
    PASS_EQUAL(bytes(1250000, 4390000, -1), @"1.2 MB of 4.3 MB downloaded", "a decimal for small files")
    PASS_EQUAL(bytes(300000000, 1200000000, -1), @"0.3 GB of 1.2 GB downloaded", "both in the unit of the total")
    PASS_EQUAL(bytes(300500, 830687, -1), @"300 kB of 830 kB downloaded", "kilobytes have no decimals")
    PASS_EQUAL(bytes(0, 198216663, -1), @"0 MB of 198 MB downloaded", "nothing yet")
    PASS_EQUAL(bytes(198216662, 198216663, -1), @"198 MB of 198 MB downloaded", "almost everything")
    PASS_EQUAL(bytes(197999999, 198216663, -1), @"197 MB of 198 MB downloaded", "rounded down")
    PASS_EQUAL(bytes(12400000, 0, 30), @"12 MB downloaded", "no total, so no time either")
  END_SET("wording of downloads")

  [pool release];
  return 0;
}
