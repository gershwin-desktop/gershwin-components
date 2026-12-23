/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BTApplication.h"
#import "BTCommandLine.h"

#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int requests[2];

static void requestCancel(int signalNumber)
{
    char byte = (char)signalNumber;
    ssize_t written = write(requests[1], &byte, 1);
    (void)written;
}

/* Waits for a signal on a thread of its own: in the terminal the main one
   waits for Wine. */
@interface BTCancelWatcher : NSObject
+ (void)watch:(BTCommandLine *)commandLine;
+ (void)quit:(id)application;
@end

@implementation BTCancelWatcher

+ (void)watch:(BTCommandLine *)commandLine
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char byte = 0;
    while (read(requests[0], &byte, 1) == 1) {
        if (commandLine != nil) {
            [commandLine cancel];
        } else {
            [self performSelectorOnMainThread:@selector(quit:) withObject:nil waitUntilDone:NO];
        }
    }
    [pool release];
}

+ (void)quit:(id)application
{
    [[NSApplication sharedApplication] terminate:application];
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
    BOOL usesWindows = [commandLine usesWindows];
    [NSThread detachNewThreadSelector:@selector(watch:) toTarget:[BTCancelWatcher class]
                           withObject:usesWindows ? nil : commandLine];
    if (usesWindows) {
        if (getenv("DISPLAY") == NULL) {
            fprintf(stderr, "%s\n", [NSLocalizedString(@"There is no display. -noGui works in the terminal, but "
                @"Windows installers need a display even then.", @"Error") UTF8String]);
            [pool release];
            return BTExitFailed;
        }
        BTApplication *delegate = [[BTApplication alloc] initWithCommandLine:commandLine];
        [[NSApplication sharedApplication] setDelegate:delegate];
        [NSApp run];
        [delegate release];
        [pool release];
        return BTExitDone;
    }

    BTExitStatus status = [commandLine run];
    /* The command line stays: the thread may still use it. */
    [pool release];
    return status;
}
