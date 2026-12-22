/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCommandLine.h"

#include <signal.h>
#include <stdio.h>
#include <unistd.h>

static int requests[2];

static void requestCancel(int signalNumber)
{
    char byte = (char)signalNumber;
    ssize_t written = write(requests[1], &byte, 1);
    (void)written;
}

/* Waits for a signal on a thread of its own: the main one waits for Wine. */
@interface BTCancelWatcher : NSObject
+ (void)watch:(BTCommandLine *)commandLine;
@end

@implementation BTCancelWatcher

+ (void)watch:(BTCommandLine *)commandLine
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char byte = 0;
    while (read(requests[0], &byte, 1) == 1) {
        [commandLine cancel];
    }
    [pool release];
}

@end

int main(int argc, const char *argv[])
{
    (void)argc;
    (void)argv;
    /* A launcher can leave signals blocked, and Wine's processes would
       inherit that: its server could then not be ended properly. */
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, NULL);

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    NSError *error = nil;
    BTCommandLine *commandLine = [[BTCommandLine alloc]
        initWithArguments:[arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)] error:&error];
    if (commandLine == nil) {
        fprintf(stderr, "%s\n\n%s\n", [[error localizedDescription] UTF8String], [[BTCommandLine usage] UTF8String]);
        [pool release];
        return BTExitFailed;
    }
    if (pipe(requests) != 0) {
        perror("Bottler");
        [pool release];
        return BTExitFailed;
    }
    struct sigaction action = { .sa_handler = requestCancel, .sa_flags = SA_RESTART };
    sigaction(SIGINT, &action, NULL);
    sigaction(SIGTERM, &action, NULL);
    sigaction(SIGHUP, &action, NULL);
    [NSThread detachNewThreadSelector:@selector(watch:) toTarget:[BTCancelWatcher class] withObject:commandLine];

    BTExitStatus status = [commandLine run];
    /* The command line stays: the thread may still use it. */
    [pool release];
    return status;
}
