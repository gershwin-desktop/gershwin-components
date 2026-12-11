/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPToolOutput.h"

#include <math.h>

/* The fields of one "lspci -mm" line: words, and quoted strings that may
 * hold spaces. Options such as -r01 are fields too, which the caller skips. */
static NSArray *SPMachineFields(NSString *line)
{
    NSMutableArray *fields = [NSMutableArray array];
    NSUInteger length = [line length];
    NSUInteger i = 0;
    while (i < length) {
        unichar c = [line characterAtIndex:i];
        if (c == ' ' || c == '\t') {
            i++;
            continue;
        }
        if (c == '"') {
            NSRange close = [line rangeOfString:@"\""
                                        options:0
                                          range:NSMakeRange(i + 1, length - i - 1)];
            NSUInteger end = (close.location == NSNotFound) ? length : close.location;
            [fields addObject:[line substringWithRange:NSMakeRange(i + 1, end - i - 1)]];
            i = end + 1;
        } else {
            NSUInteger start = i;
            while (i < length && [line characterAtIndex:i] != ' '
                   && [line characterAtIndex:i] != '\t') {
                i++;
            }
            [fields addObject:[line substringWithRange:NSMakeRange(start, i - start)]];
        }
    }
    return fields;
}

/* "Unassigned class [ffff]" names no class at all */
static NSString *SPReadableClass(NSString *deviceClass)
{
    if ([deviceClass length] == 0 || [deviceClass hasPrefix:@"Unassigned class"]) {
        return @"Other device";
    }
    return deviceClass;
}

@implementation SPToolOutput

+ (NSArray *)bluetoothRowsFromNextBSDStatus:(NSString *)text exitStatus:(int)status
{
    NSMutableArray *rows = [NSMutableArray array];
    if (status != 0) {
        /* bluetooth(8) prints this when the Mach service has no server,
         * and "RPC failed" when the daemon died during the call. */
        if ([text rangeOfString:@"is bluetoothd running"].location != NSNotFound
            || [text rangeOfString:@"RPC failed"].location != NSNotFound) {
            [rows addObject:@[@"Bluetooth Service:", @"Not running"]];
        } else {
            [rows addObject:@[@"Bluetooth:", @"Not available"]];
        }
        return rows;
    }

    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    NSString *state = nil;
    NSString *paired = nil;
    NSUInteger connected = 0;
    NSMutableArray *firmware = [NSMutableArray array];
    NSMutableArray *controllerRows = nil;
    BOOL inFirstController = NO;
    BOOL noControllers = NO;
    NSDictionary *labels = @{ @"name": @"Adapter Name:", @"address": @"Adapter Address:",
                              @"transport": @"Transport:", @"state": @"Controller State:",
                              @"powered": @"Powered:", @"discoverable": @"Discoverable:",
                              @"features": @"Features:" };

    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound || colon.location == 0) {
            continue;
        }
        NSString *key = [[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:spaces];
        NSString *value = [[line substringFromIndex:NSMaxRange(colon)] stringByTrimmingCharactersInSet:spaces];
        if (![line hasPrefix:@" "]) {
            inFirstController = NO;
            if ([key isEqualToString:@"state"]) {
                state = value;
            } else if ([key isEqualToString:@"paired"]) {
                paired = value;
            } else if ([key isEqualToString:@"connected"]) {
                connected++;
            } else if ([key isEqualToString:@"firmware"]) {
                [firmware addObject:value];
            } else if ([key isEqualToString:@"controllers"]) {
                noControllers = [value isEqualToString:@"none"];
            } else if ([key isEqualToString:@"controller"] && controllerRows == nil) {
                controllerRows = [NSMutableArray array];
                [controllerRows addObject:@[@"Controller:", value]];
                inFirstController = YES;
            }
            continue;
        }
        if (!inFirstController) {
            continue;
        }
        NSString *label = [labels objectForKey:key];
        if (label == nil) {
            continue;
        }
        BOOL flag = [key isEqualToString:@"powered"] || [key isEqualToString:@"discoverable"];
        if (flag && [value hasPrefix:@"on"]) {
            value = [@"Yes" stringByAppendingString:[value substringFromIndex:2]];
        } else if (flag && [value hasPrefix:@"off"]) {
            value = [@"No" stringByAppendingString:[value substringFromIndex:3]];
        }
        [controllerRows addObject:@[label, value]];
    }

    if (state == nil && controllerRows == nil) {
        [rows addObject:@[@"Bluetooth:", @"Not available"]];
        return rows;
    }
    if (state != nil) {
        [rows addObject:@[@"Bluetooth Service:", state]];
    }
    if (controllerRows != nil) {
        [rows addObjectsFromArray:controllerRows];
    } else if (noControllers) {
        [rows addObject:@[@"Controller:", @"None"]];
    }
    for (NSString *f in firmware) {
        [rows addObject:@[@"Firmware:", f]];
    }
    if (paired != nil) {
        [rows addObject:@[@"Paired Devices:", paired]];
    }
    [rows addObject:@[@"Connected Devices:", [NSString stringWithFormat:@"%lu", (unsigned long)connected]]];
    return rows;
}

+ (NSArray *)pciRowsFromLspciMachineOutput:(NSString *)text
{
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSMutableArray *fields = [NSMutableArray array];
        for (NSString *field in SPMachineFields(line)) {
            // -rXX and -pXX are the revision and programming interface
            if (![field hasPrefix:@"-"]) {
                [fields addObject:field];
            }
        }
        if ([fields count] < 4) {
            continue;
        }
        NSString *slot = [fields objectAtIndex:0];
        NSString *vendor = [fields objectAtIndex:2];
        NSString *device = [fields objectAtIndex:3];
        NSString *name = ([vendor length] > 0)
            ? [NSString stringWithFormat:@"%@ %@", vendor, device] : device;
        [rows addObject:@[
            [SPReadableClass([fields objectAtIndex:1]) stringByAppendingString:@":"],
            [NSString stringWithFormat:@"%@ (slot %@)", name, slot]
        ]];
    }
    return rows;
}

+ (NSArray *)displayRowsFromXrandrOutput:(NSString *)text
{
    NSMutableArray *rows = [NSMutableArray array];
    BOOL inConnectedOutput = NO;
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];

    for (NSString *rawLine in [text componentsSeparatedByString:@"\n"]) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:spaces];
        if ([line length] == 0) {
            continue;
        }
        BOOL indented = [rawLine hasPrefix:@" "] || [rawLine hasPrefix:@"\t"];
        NSArray *words = [line componentsSeparatedByCharactersInSet:spaces];

        if (!indented && [line hasPrefix:@"Screen "]) {
            // Screen 0: minimum 1 x 1, current 1280 x 800, maximum 1280 x 800
            inConnectedOutput = NO;
            NSRange current = [line rangeOfString:@"current "];
            if (current.location != NSNotFound) {
                NSString *rest = [line substringFromIndex:NSMaxRange(current)];
                NSString *size = [[rest componentsSeparatedByString:@","] objectAtIndex:0];
                NSString *label = [[[line componentsSeparatedByString:@":"] objectAtIndex:0]
                                   stringByAppendingString:@":"];
                [rows addObject:@[label, size]];
            }
            continue;
        }

        if (!indented) {
            // <output> connected [primary] 1280x800+0+0 (...) 344mm x 194mm
            inConnectedOutput = [words count] > 1
                && [[words objectAtIndex:1] isEqualToString:@"connected"];
            if (!inConnectedOutput) {
                continue;
            }
            if ([rows count] > 0) {
                [rows addObject:@[@"", @""]];
            }
            NSString *resolution = nil;
            BOOL primary = NO;
            NSString *widthMM = nil;
            NSString *heightMM = nil;
            for (NSUInteger i = 2; i < [words count]; i++) {
                NSString *word = [words objectAtIndex:i];
                if ([word isEqualToString:@"primary"]) {
                    primary = YES;
                } else if (resolution == nil && [word rangeOfString:@"+"].location != NSNotFound
                           && [word rangeOfString:@"x"].location != NSNotFound) {
                    NSString *size = [[word componentsSeparatedByString:@"+"] objectAtIndex:0];
                    resolution = [size stringByReplacingOccurrencesOfString:@"x"
                                                                 withString:@" x "];
                } else if ([word hasSuffix:@"mm"] && i + 2 < [words count]
                           && [[words objectAtIndex:i + 1] isEqualToString:@"x"]) {
                    widthMM = [word substringToIndex:[word length] - 2];
                    NSString *h = [words objectAtIndex:i + 2];
                    heightMM = [h hasSuffix:@"mm"] ? [h substringToIndex:[h length] - 2] : h;
                }
            }
            [rows addObject:@[[NSString stringWithFormat:@"Display %@:", [words objectAtIndex:0]],
                              resolution ?: @"Connected"]];
            if (primary) {
                [rows addObject:@[@"Main Display:", @"Yes"]];
            }
            // A virtual screen reports 0mm; that is no size
            if ([widthMM intValue] > 0 && [heightMM intValue] > 0) {
                [rows addObject:@[@"Size:", [NSString stringWithFormat:@"%d x %d cm",
                    (int)lround([widthMM intValue] / 10.0),
                    (int)lround([heightMM intValue] / 10.0)]]];
            }
            continue;
        }

        if (inConnectedOutput) {
            //    1920x1080     60.00*+  59.94
            for (NSUInteger i = 1; i < [words count]; i++) {
                NSString *word = [words objectAtIndex:i];
                if ([word rangeOfString:@"*"].location != NSNotFound) {
                    double rate = [word doubleValue];
                    // A virtual screen reports 0.00; that is no rate
                    if (rate > 0) {
                        [rows addObject:@[@"Refresh Rate:",
                            [NSString stringWithFormat:@"%.0f Hz", rate]]];
                    }
                }
            }
        }
    }
    return rows;
}

@end
