/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "GSShortcutActions.h"

/* The modes Screenshot takes on its command line, short and long form. */
static NSString *ScreenshotActionForFlag(NSString *flag)
{
    if ([flag isEqualToString:@"-s"] || [flag isEqualToString:@"--screen"]) {
        return PPLocalizedStringForClass(@"Save Picture of Screen", NSClassFromString(@"GlobalShortcutsController"));
    }
    if ([flag isEqualToString:@"-a"] || [flag isEqualToString:@"--area"]) {
        return PPLocalizedStringForClass(@"Save Picture of Selected Area", NSClassFromString(@"GlobalShortcutsController"));
    }
    if ([flag isEqualToString:@"-w"] || [flag isEqualToString:@"--window"]) {
        return PPLocalizedStringForClass(@"Save Picture of Window", NSClassFromString(@"GlobalShortcutsController"));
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
        return [NSString stringWithFormat:PPLocalizedStringForClass(@"Open %@", NSClassFromString(@"GlobalShortcutsController")), program];
    }
    return command;
}
