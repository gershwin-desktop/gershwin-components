/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SCTwoSidedScan.h"

static SCTwoSidedScan *
scanOf(NSArray *fronts, NSArray *backs)
{
  SCTwoSidedScan *scan = [[SCTwoSidedScan new] autorelease];

  for (id page in fronts)
    {
      [scan addPage: page];
    }
  [scan setPass: SCTwoSidedPassBacks];
  for (id page in backs)
    {
      [scan addPage: page];
    }
  return scan;
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("how both sides can be scanned")
    NSArray *simplex = @[@"Flatbed", @"ADF"];
    NSArray *duplex = @[@"Flatbed", @"ADF", @"ADF Duplex"];

    PASS([SCTwoSidedScan methodForSource: @"ADF" amongSources: simplex]
         == SCTwoSidedSemiManual, "airscan feeder by hand");
    PASS([SCTwoSidedScan methodForSource: @"Automatic Document Feeder" amongSources: nil]
         == SCTwoSidedSemiManual, "named feeder by hand");
    PASS([SCTwoSidedScan methodForSource: @"ADF" amongSources: duplex]
         == SCTwoSidedDuplex, "the scanner's duplex is preferred");
    PASS([SCTwoSidedScan methodForSource: @"ADF Duplex" amongSources: duplex]
         == SCTwoSidedDuplex, "duplex chosen as source");
    PASS([SCTwoSidedScan methodForSource: @"Flatbed" amongSources: duplex]
         == SCTwoSidedNone, "not for the flatbed");
    PASS([SCTwoSidedScan methodForSource: nil amongSources: duplex]
         == SCTwoSidedNone, "not without a source");
    PASS_EQUAL([SCTwoSidedScan duplexSourceAmong: duplex], @"ADF Duplex", "duplex source");
    PASS_EQUAL([SCTwoSidedScan singleSidedSourceAmong:
                 (@[@"Flatbed", @"ADF Duplex", @"ADF Back", @"ADF Front"])],
               @"ADF Front", "one-sided source, not the back side one");
    PASS([SCTwoSidedScan singleSidedSourceAmong: (@[@"ADF Duplex"])] == nil,
         "a scanner that only does duplex");
  END_SET("how both sides can be scanned")

  START_SET("reading order")
    SCTwoSidedScan *scan = scanOf(@[@"1", @"3", @"5"], @[@"6", @"4", @"2"]);

    PASS_EQUAL([scan collatedPages], (@[@"1", @"2", @"3", @"4", @"5", @"6"]),
               "backs of a turned stack are interleaved last first");
    PASS_EQUAL([scanOf(@[@"1"], @[@"2"]) collatedPages], (@[@"1", @"2"]), "one sheet");
    PASS([scanOf(@[@"1", @"3"], @[@"4"]) collatedPages] == nil, "a back missing");
    PASS([scanOf(@[@"1"], @[@"4", @"2"]) collatedPages] == nil, "a back too many");
    PASS([scanOf(@[], @[]) collatedPages] == nil, "nothing scanned");
  END_SET("reading order")

  START_SET("scanning the backs again")
    SCTwoSidedScan *scan = scanOf(@[@"1", @"3"], @[@"4"]);

    PASS_EQUAL([scan removeBacks], (@[@"4"]), "the dropped pages are returned");
    PASS([[scan backs] count] == 0 && [[scan fronts] count] == 2, "the fronts stay");
    [scan addPage: @"4"];
    [scan addPage: @"2"];
    PASS_EQUAL([scan collatedPages], (@[@"1", @"2", @"3", @"4"]), "sorted after the second try");
  END_SET("scanning the backs again")

  [pool drain];
  return 0;
}
