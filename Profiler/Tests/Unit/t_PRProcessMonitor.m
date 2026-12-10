/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "PRProcessMonitor.h"
#import "PRProcessInfo.h"

static NSString *nameFor(NSString *kernelName, NSString *commandLine)
{
    return [PRProcessMonitor displayNameForKernelName:kernelName
                                          commandLine:commandLine];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("display names")
    PASS_EQUAL(nameFor(@"Menu", @"/System/Library/CoreServices/Applications/Menu.app/Menu\0"),
               @"Menu", "a short kernel name is kept");
    PASS_EQUAL(nameFor(@"29", @"sbx-telemetry-collector\0"),
               @"sbx-telemetry-collector",
               "a program started from file descriptor 29 is not called \"29\"");
    PASS_EQUAL(nameFor(@"7", @"/usr/bin/worker\0--fast\0"),
               @"worker", "the first argument names it, without its directory");
    PASS_EQUAL(nameFor(@"2048", @"2048\0"),
               @"2048", "a program really called by a number keeps its name");
    PASS_EQUAL(nameFor(@"environment-man",
                       @"/usr/bin/environment-manager\0--daemon\0"),
               @"environment-manager",
               "a name the kernel cut after 15 characters is shown in full");
    PASS_EQUAL(nameFor(@"Web Content", @"/usr/lib/firefox/firefox\0-contentproc\0"),
               @"Web Content", "a name the program gave itself is kept");
    PASS_EQUAL(nameFor(@"kworker/0:1", @""),
               @"kworker/0:1", "no command line keeps the kernel name");
    PASS_EQUAL(nameFor(@"", @"/bin/demo\0"),
               @"demo", "no kernel name falls back to the program");
    END_SET("display names")

#if defined(__linux__)
    START_SET("this process")
    PRProcessMonitor *monitor = [[PRProcessMonitor new] autorelease];
    PRProcessInfo *me = [monitor processWithIdentifier:getpid()];
    /* The tool's name is longer than the kernel keeps */
    PASS_EQUAL([me name], @"t_PRProcessMonitor",
               "the own process is listed under its full name");
    END_SET("this process")
#endif

    [pool release];
    return 0;
}
