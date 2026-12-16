/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which menu extras are shown, and what of it is saved: a list given on
   the command line (-GSMenuExtraEnabled '(...)') applies to that run
   only and is never saved; a saved list gets the extras enabled by default
   added once.  Copies of this tool run with a defaults directory of their
   own (GNUSTEP_HOME).  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuExtraEnabledPreference.h"
#include <limits.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *Joined(id list)
{
    if (list == nil) {
        return @"(none)";
    }
    NSArray *items = [list isKindOfClass:[NSSet class]] ? [list allObjects] : list;
    if ([items count] == 0) {
        return @"(empty)";
    }
    return [[items sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","];
}

/* In a copy: what the mode asks, printed on one line. */
static int Child(NSString *mode)
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *line = @"";
    if ([mode isEqualToString:@"save"]) {
        [defaults setObject:@[ @"com.example.clock" ] forKey:MenuExtraEnabledKey];
        [defaults synchronize];
    } else if ([mode isEqualToString:@"shown"]) {
        NSSet *shown = MenuExtraEnabledSet(defaults, @[ @"com.example.media" ]);
        line = [NSString stringWithFormat:@"%@ %@", Joined(shown),
                         MenuExtraEnabledFromArguments(defaults) ? @"arguments" : @"saved"];
    } else if ([mode isEqualToString:@"saved"]) {
        line = Joined([[defaults persistentDomainForName:[[NSProcessInfo processInfo] processName]]
                          objectForKey:MenuExtraEnabledKey]);
    }
    printf("%s\n", [line UTF8String]);
    fflush(stdout);
    return 0;
}

static NSString *gSelf;
static NSString *gHome;

static NSString *Run(NSArray *arguments)
{
    NSTask *task = [[NSTask new] autorelease];
    NSPipe *pipe = [NSPipe pipe];
    NSMutableDictionary *environment =
        [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    [environment setObject:gHome forKey:@"GNUSTEP_HOME"];
    [task setLaunchPath:gSelf];
    [task setArguments:arguments];
    [task setEnvironment:environment];
    [task setStandardOutput:pipe];
    [task launch];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc > 1 && strcmp(argv[1], "-child") == 0) {
        int result = Child([NSString stringWithUTF8String:argv[2]]);
        [pool release];
        return result;
    }
    char path[PATH_MAX];
    gSelf = realpath(argv[0], path) ? [NSString stringWithUTF8String:path]
                                    : [NSString stringWithUTF8String:argv[0]];
    gHome = [NSTemporaryDirectory() stringByAppendingPathComponent:
             [NSString stringWithFormat:@"t_MenuExtraEnabledPreference-%d", (int)getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:gHome withIntermediateDirectories:YES
                                               attributes:nil error:NULL];

    START_SET("no list saved")
    PASS_EQUAL(Run(@[ @"-child", @"shown" ]), @"(none) saved", "every extra is shown");
    PASS_EQUAL(Run(@[ @"-child", @"saved" ]), @"(none)", "and nothing is saved");
    END_SET("no list saved")

    START_SET("a saved list")
    Run(@[ @"-child", @"save" ]);
    PASS_EQUAL(Run(@[ @"-child", @"saved" ]), @"com.example.clock", "the list is saved");
    PASS_EQUAL(Run(@[ @"-child", @"shown" ]), @"com.example.clock,com.example.media saved",
               "the extras enabled by default are added to it");
    PASS_EQUAL(Run(@[ @"-child", @"saved" ]), @"com.example.clock,com.example.media",
               "and saved with it, once");
    END_SET("a saved list")

    START_SET("a list from the command line")
    Run(@[ @"-child", @"save" ]);
    PASS_EQUAL(Run(@[ @"-child", @"shown", @"-GSMenuExtraEnabled", @"()" ]), @"(empty) arguments",
               "an empty list shows no extra, not even those enabled by default");
    PASS_EQUAL(Run(@[ @"-child", @"saved" ]), @"com.example.clock",
               "the saved list is left as it was");
    PASS_EQUAL(Run(@[ @"-child", @"shown", @"-GSMenuExtraEnabled", @"(com.example.wlan)" ]),
               @"com.example.wlan arguments", "a list shows what it names");
    PASS_EQUAL(Run(@[ @"-child", @"saved" ]), @"com.example.clock", "and is not saved either");
    PASS_EQUAL(Run(@[ @"-child", @"shown" ]), @"com.example.clock,com.example.media saved",
               "the next run without it shows the saved list again");
    END_SET("a list from the command line")

    [[NSFileManager defaultManager] removeItemAtPath:gHome error:NULL];
    [pool release];
    return 0;
}
