/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "PRDTraceRecorder.h"

/* dtrace -c splits on white space, so arguments with spaces go through a
   launch script; this runs that script and reads back what arrived. */
static NSArray *argumentsAfterLaunchScript(NSArray *arguments)
{
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"t_PRDTrace-%d", (int)getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil error:NULL];
    NSString *script = [dir stringByAppendingPathComponent:@"launch.sh"];
    NSMutableArray *words = [NSMutableArray arrayWithObjects:
                             @"/usr/bin/printf", @"%s\\n", nil];
    [words addObjectsFromArray:arguments];
    [[PRDTraceRecorder launchScriptForCommandWords:words]
        writeToFile:script atomically:YES encoding:NSUTF8StringEncoding error:NULL];

    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    [task setLaunchPath:@"/bin/sh"];
    [task setArguments:[NSArray arrayWithObject:script]];
    [task setStandardOutput:pipe];
    [task launch];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    [task release];
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];

    NSString *text = [[[NSString alloc] initWithData:data
                                            encoding:NSUTF8StringEncoding] autorelease];
    NSMutableArray *lines = [NSMutableArray arrayWithArray:
                             [text componentsSeparatedByString:@"\n"]];
    [lines removeLastObject];
    return lines;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    NSArray *plain = @[@"/usr/bin/gzip", @"-9", @"file.txt"];
    NSArray *spaced = @[@"/usr/bin/gzip", @"My File.txt"];
    NSArray *empty = @[@"/usr/bin/grep", @""];
    NSArray *tabbed = @[@"/usr/bin/grep", @"a\tb"];
    NSArray *awkward = @[@"My File.txt", @"it's", @"$(id)", @"", @"a\"b"];

    START_SET("splitting")
        PASS([PRDTraceRecorder commandWordsSurviveSplitting:plain],
             "plain words go to dtrace -c as they are");
        PASS(![PRDTraceRecorder commandWordsSurviveSplitting:spaced],
             "a word with a space would be split");
        PASS(![PRDTraceRecorder commandWordsSurviveSplitting:empty],
             "an empty word would vanish");
        PASS(![PRDTraceRecorder commandWordsSurviveSplitting:tabbed],
             "a tab splits as well");
    END_SET("splitting")

    START_SET("launch script")
        PASS_EQUAL(argumentsAfterLaunchScript(awkward), awkward,
                   "every argument arrives exactly as given");
    END_SET("launch script")

    [arp release];
    return 0;
}
