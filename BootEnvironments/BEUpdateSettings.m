/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BEUpdateSettings.h"

NSString *const BEBootenvUpdatePath = @"/usr/libexec/nextbsd/bootenv-update";
NSString *const BEBootenvUpdateConfPath = @"/Local/Library/Preferences/org.nextbsd.bootenv-update.conf";

/* bootenv-update's own defaults. */
static const NSInteger BEDefaultKeptVersions = 3;
static const NSInteger BEFewestKeptVersions = 2;

NSArray *BEKeptVersionChoices(void)
{
    return @[@2, @3, @5, @10];
}

/* The digits of a "keep = N" line, or nil; trailing text after the number is
   ignored as the sed expression in bootenv-update ignores it. */
static NSString *BEKeepValue(NSString *line)
{
    NSScanner *scanner = [NSScanner scannerWithString:line];
    [scanner setCharactersToBeSkipped:nil];
    NSCharacterSet *blank = [NSCharacterSet whitespaceCharacterSet];
    NSString *digits = nil;
    [scanner scanCharactersFromSet:blank intoString:NULL];
    if (![scanner scanString:@"keep" intoString:NULL]) {
        return nil;
    }
    [scanner scanCharactersFromSet:blank intoString:NULL];
    if (![scanner scanString:@"=" intoString:NULL]) {
        return nil;
    }
    [scanner scanCharactersFromSet:blank intoString:NULL];
    if (![scanner scanCharactersFromSet:[NSCharacterSet decimalDigitCharacterSet] intoString:&digits]) {
        return nil;
    }
    return digits;
}

NSInteger BEKeptVersionsFromConf(NSString *contents)
{
    NSInteger keep = BEDefaultKeptVersions;
    for (NSString *line in [contents componentsSeparatedByString:@"\n"]) {
        NSString *value = BEKeepValue(line);
        if (value != nil) {
            keep = [value integerValue];
        }
    }
    return MAX(keep, BEFewestKeptVersions);
}

NSString *BEConfWithKeptVersions(NSString *contents, NSInteger keep)
{
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *line in [contents componentsSeparatedByString:@"\n"]) {
        if (BEKeepValue(line) == nil) {
            [lines addObject:line];
        }
    }
    /* A file ending in a newline leaves an empty last element. */
    while ([lines count] > 0 && [[lines lastObject] length] == 0) {
        [lines removeLastObject];
    }
    [lines addObject:[NSString stringWithFormat:@"keep=%ld", (long)keep]];
    return [[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
}
