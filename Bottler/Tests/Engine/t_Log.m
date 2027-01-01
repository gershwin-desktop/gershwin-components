/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_Log.m - the file that says what happened while a program was installed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BTLog.h"
#import "BTDownload.h"
#import "TestHTTPServer.h"
#include <unistd.h>

static NSTask *shell(NSString *script)
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/bin/sh"];
    [task setArguments:@[@"-c", script]];
    return task;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *files = [NSFileManager defaultManager];

    START_SET("the log of an installation")
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_Log-%d", getpid()]];
        NSError *error = nil;
        BTLog *log = [BTLog beginInFolder:folder name:@"Notepad++.Notepad++" error:&error];
        PASS(log != nil, "a log is begun");
        [BTLog note:@"Preparing Windows..."];

        NSTask *task = shell(@"echo to-output; echo to-errors >&2; exit 3");
        [BTLog launch:task collectingOutput:YES];
        [task waitUntilExit];
        [BTLog ended:task];
        NSString *path = [log path];
        [log end];
        [BTLog note:@"after the end"];

        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        PASS([path hasPrefix:folder], "it is in the folder given");
        PASS([text rangeOfString:@"Preparing Windows..."].length > 0, "the step is there");
        PASS([text rangeOfString:@"/bin/sh -c"].length > 0, "the program started is there");
        PASS([text rangeOfString:@"\nto-output\n"].length > 0, "what it printed");
        PASS([text rangeOfString:@"\nto-errors\n"].length > 0, "what it printed as errors");
        PASS([text rangeOfString:@"ended with status 3"].length > 0, "how it ended");
        PASS([text rangeOfString:@"after the end"].length == 0, "nothing is added after the end");

        NSTask *other = shell(@"exit 0");
        [BTLog launch:other collectingOutput:YES];
        [other waitUntilExit];
        PASS([other terminationStatus] == 0, "without a log programs start as ever");
        [files removeItemAtPath:folder error:NULL];
    END_SET("the log of an installation")

    START_SET("what a window shows of the log")
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_Log-tail-%d", getpid()]];
        BTLog *log = [BTLog beginInFolder:folder name:@"tail" error:NULL];
        BTLogTail *tail = [[[BTLogTail alloc] initWithPath:[log path]] autorelease];
        [BTLog note:@"one"];
        PASS([[tail newText] hasSuffix:@" one\n"], "the line written so far");
        PASS([tail newText] == nil, "and only once");
        NSTask *task = shell(@"printf half");
        [BTLog launch:task collectingOutput:YES];
        [task waitUntilExit];
        PASS([[tail newText] hasSuffix:@"printf half\n"], "a line is not shown before its end");
        [BTLog append:@"two" toPath:[log path]];
        PASS([[tail newText] hasPrefix:@"half"], "it comes once it is complete");
        [log end];
        [files removeItemAtPath:folder error:NULL];
    END_SET("what a window shows of the log")

    START_SET("downloads")
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_Log-download-%d", getpid()]];
        TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler:
            ^NSData *(NSString *path, NSDictionary *headers) {
                (void)headers;
                return TestHTTPResponse([path isEqual:@"/npp.exe"] ? 200 : 404, @{}, @"hi");
            }];
        NSString *address = [[server base] stringByAppendingString:@"/npp.exe"];
        NSString *missing = [[server base] stringByAppendingString:@"/gone.exe"];
        NSString *sum = [BTDownload sha256OfData:[@"hi" dataUsingEncoding:NSUTF8StringEncoding]];
        BTLog *log = [BTLog beginInFolder:folder name:@"download" error:NULL];
        PASS([BTDownload downloadURLString:address toPath:[folder stringByAppendingPathComponent:@"npp.exe"]
                                   sha256:sum size:2 progress:nil error:NULL], "the file arrives");
        [BTDownload downloadURLString:missing toPath:[folder stringByAppendingPathComponent:@"gone.exe"]
                               sha256:sum size:2 progress:nil error:NULL];
        NSString *text = [NSString stringWithContentsOfFile:[log path] encoding:NSUTF8StringEncoding error:NULL];
        [log end];
        PASS([text rangeOfString:address].length > 0, "the address is named");
        PASS([text rangeOfString:@"HTTP 200, 2 bytes"].length > 0, "what came");
        PASS([text rangeOfString:missing].length > 0, "the address that failed is named");
        PASS([text rangeOfString:@"404"].length > 0, "and why it failed");
        [server release];
        [files removeItemAtPath:folder error:NULL];
    END_SET("downloads")

    [pool release];
    return 0;
}
