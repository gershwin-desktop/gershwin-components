/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuLaunch.h"

BOOL MenuLaunchProcess(NSArray *argv)
{
    if ([argv count] == 0) {
        return NO;
    }
    @try {
        NSTask *task = [NSTask launchedTaskWithLaunchPath:[argv objectAtIndex:0]
                                                arguments:[argv subarrayWithRange:
                                                              NSMakeRange(1, [argv count] - 1)]];
        return task != nil;
    } @catch (NSException *exception) {
        NSLog(@"Menu: %@ did not start: %@", [argv objectAtIndex:0], [exception reason]);
        return NO;
    }
}

static NSString *const MenuOpener = @"/System/Library/Tools/gopen";

NSArray *MenuOpenCommand(NSString *path, NSString *opener)
{
    if ([path length] == 0) {
        return nil;
    }
    if (opener != nil && [[NSFileManager defaultManager] isExecutableFileAtPath:opener]) {
        return @[ opener, path ];
    }
    if ([[path pathExtension] isEqualToString:@"app"]) {
        NSString *executable = [[NSBundle bundleWithPath:path] executablePath];
        if (executable != nil && [[NSFileManager defaultManager] isExecutableFileAtPath:executable]) {
            return @[ executable ];
        }
    }
    return nil;
}

BOOL MenuOpenPath(NSString *path)
{
    NSArray *command = MenuOpenCommand(path, MenuOpener);
    if (command == nil) {
        NSLog(@"Menu: nothing opens %@", path);
        return NO;
    }
    return MenuLaunchProcess(command);
}
