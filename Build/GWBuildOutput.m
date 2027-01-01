/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBuildOutput.h"

@implementation GWBuildOutput

+ (NSInteger)percentInOutput:(NSString *)output
{
    NSInteger percent = -1;
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if (![line hasPrefix:@"["]) {
            continue;
        }
        NSScanner *scanner = [NSScanner scannerWithString:[line substringFromIndex:1]];
        NSInteger done = 0, total = 0;
        if (![scanner scanInteger:&done]) {
            continue;
        }
        if ([scanner scanString:@"%]" intoString:NULL]) {
            percent = done;
        } else if ([scanner scanString:@"/" intoString:NULL] && [scanner scanInteger:&total]
                   && [scanner scanString:@"]" intoString:NULL] && total > 0) {
            percent = done * 100 / total;
        }
    }
    return percent;
}

@end
