/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Starting programs from the bar and its search, with stand-in programs;
   headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuLaunch.h"

/* Waits up to seconds for the file at path to hold a line. */
static NSString *WaitForFile(NSString *path, NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        if ([text hasSuffix:@"\n"]) {
            return text;
        }
        [NSThread sleepForTimeInterval:0.05];
    }
    return nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_MenuLaunch-%d", getpid()]];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *record = [root stringByAppendingPathComponent:@"record"];
    NSDictionary *executable = [NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                           forKey:NSFilePosixPermissions];
    /* A command that takes its time, then notes its arguments. */
    NSString *command = [root stringByAppendingPathComponent:@"slowcommand"];
    NSString *script = [NSString stringWithFormat:@"#!/bin/sh\nsleep 1\necho \"ran $*\" > '%@'\n", record];
    [fm createFileAtPath:command contents:[script dataUsingEncoding:NSUTF8StringEncoding]
              attributes:executable];

    START_SET("commands");
    {
        NSDate *start = [NSDate date];
        BOOL started = MenuLaunchProcess([NSArray arrayWithObjects:command, @"one", @"two", nil]);
        NSTimeInterval took = -[start timeIntervalSinceNow];
        PASS(started, "a command starts");
        PASS(took < 0.5, "the bar does not wait for the command");
        PASS_EQUAL(WaitForFile(record, 5), @"ran one two\n", "the command runs itself, with its arguments");
        PASS(!MenuLaunchProcess([NSArray arrayWithObject:[root stringByAppendingPathComponent:@"none"]]),
             "a missing command does not start");
        PASS(!MenuLaunchProcess([NSArray array]), "nothing to start starts nothing");
    }
    END_SET("commands");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
