/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSShortcutActions.h"

/* The pane's own table; a program without the pane (the unit tests) has
   none and gets the English text. */
static NSString *ShortcutText(NSString *key)
{
    Class pane = NSClassFromString(@"GlobalShortcutsController");
    NSBundle *bundle = pane ? [NSBundle bundleForClass:pane] : [NSBundle mainBundle];
    return [bundle localizedStringForKey:key value:@"" table:nil];
}

/* The modes Screenshot takes on its command line, short and long form. */
static NSString *ScreenshotActionForFlag(NSString *flag)
{
    if ([flag isEqualToString:@"-s"] || [flag isEqualToString:@"--screen"]) {
        return ShortcutText(@"Save Picture of Screen");
    }
    if ([flag isEqualToString:@"-a"] || [flag isEqualToString:@"--area"]) {
        return ShortcutText(@"Save Picture of Selected Area");
    }
    if ([flag isEqualToString:@"-w"] || [flag isEqualToString:@"--window"]) {
        return ShortcutText(@"Save Picture of Window");
    }
    return nil;
}

NSString *GSActionNameForCommand(NSString *command, BOOL (^isApplication)(NSString *name))
{
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [command componentsSeparatedByCharactersInSet:
                               [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([word length] > 0) {
            [words addObject:word];
        }
    }
    if ([words count] == 0) {
        return command;
    }
    NSString *program = [words objectAtIndex:0];
    if ([program isEqualToString:@"Screenshot"] && [words count] == 2) {
        NSString *action = ScreenshotActionForFlag([words objectAtIndex:1]);
        if (action != nil) {
            return action;
        }
    }
    if ([words count] == 1 && isApplication(program)) {
        return [NSString stringWithFormat:ShortcutText(@"Open %@"), program];
    }
    return command;
}
