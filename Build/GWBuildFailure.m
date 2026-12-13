/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBuildFailure.h"

/* More would push the dialog's buttons off the screen; the build log has
 * all of them. */
static const NSUInteger GWMaxReasonLines = 10;

static BOOL GWIsCompilerError(NSString *line)
{
    return [line rangeOfString:@": error:"].location != NSNotFound
        || [line rangeOfString:@": fatal error:"].location != NSNotFound
        || [line rangeOfString:@"undefined reference to"].location != NSNotFound;
}

/* "make: ...", "gmake: ..." and "gmake[2]: ..." - make speaking for itself. */
static BOOL GWIsMakeLine(NSString *line)
{
    static NSRegularExpression *regex = nil;
    if (!regex) {
        regex = [[NSRegularExpression alloc]
            initWithPattern:@"^g?make(\\[[0-9]+\\])?: " options:0 error:NULL];
    }
    return [regex firstMatchInString:line options:0
                               range:NSMakeRange(0, [line length])] != nil;
}

@implementation GWBuildFailure

+ (NSArray<NSString *> *)reasonLinesInOutput:(NSString *)output
{
    NSArray *lines = [output componentsSeparatedByString:@"\n"];
    NSMutableArray *errors = [NSMutableArray array];
    NSUInteger i, count = [lines count];

    for (NSString *line in lines) {
        if (GWIsCompilerError(line)) {
            [errors addObject:line];
            if ([errors count] == GWMaxReasonLines) {
                break;
            }
        }
    }
    if ([errors count] > 0) {
        return errors;
    }

    /* Whatever stopped make wrote its message just before make reported the
     * failed rule; make's own line names only the rule. */
    for (i = 0; i < count; i++) {
        NSString *line = [lines objectAtIndex:i];
        if (GWIsMakeLine(line) && [line rangeOfString:@"*** "].location != NSNotFound) {
            NSUInteger j = i;
            while (j > 0) {
                NSString *before = [[lines objectAtIndex:--j]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if ([before length] > 0 && !GWIsMakeLine(before)) {
                    return @[before];
                }
            }
            return @[line];
        }
    }
    return @[];
}

@end
