/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "AUApplication.h"

int main(int argc, const char **argv)
{
    @autoreleasepool {
        NSApplication *application = [NSApplication sharedApplication];
        static AUApplication *delegate = nil;
        delegate = [[AUApplication alloc] init];
        NSMutableArray *files = [NSMutableArray array];
        for (int i = 1; i < argc; i++) {
            NSString *argument = [[NSString alloc] initWithUTF8String:argv[i]];
            /* Defaults arguments come as "-Name value". */
            if ([argument hasPrefix:@"-"]) {
                i++;
                continue;
            }
            [files addObject:argument];
        }
        [delegate setInitialFiles:files];
        [application setDelegate:(id)delegate];
        [application run];
    }
    return 0;
}
