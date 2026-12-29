/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTInstallerRun.h"
#import "BTProcessList.h"

#include <stdlib.h>
#include <sys/stat.h>

static void writeScript(NSString *path, NSString *text)
{
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    chmod([path fileSystemRepresentation], 0755);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSFileManager *fm = [NSFileManager defaultManager];

    NSArray *installers = @[@"Z:\\home\\p\\Down Loads\\setup.exe /S", @"C:\\users\\p\\Temp\\is-1.tmp\\setup.tmp /SL5",
        @"C:\\windows\\system32\\msiexec.exe /i x.msi", @"msiexec /i x.msi",
        @"\"C:\\ProgramData\\Package Cache\\{1}\\py.exe\" /burn", @"C:\\windows\\syswow64\\cmd.exe /c x.bat",
        @"/w/lib/wine/x86_64-unix/wine Z:\\d\\setup.exe", @"rundll32.exe x,y"];
    for (NSString *line in installers) {
        PASS([BTInstallerRun isInstallerCommandLine:line], "installs: %s", [line UTF8String]);
    }
    NSArray *others = @[@"/w/bin/wineserver", @"C:\\windows\\system32\\services.exe", @"C:\\windows\\explorer.exe /desktop",
        @"C:\\windows\\system32\\winedevice.exe", @"C:\\Program Files\\Template Editor\\editor.exe -first run",
        @"notepad.exe C:\\README.txt", @"C:\\Program Files (x86)\\V\\vlc.exe"];
    for (NSString *line in others) {
        PASS(![BTInstallerRun isInstallerCommandLine:line], "does not: %s", [line UTF8String]);
    }

    char pattern[] = "/tmp/t_InstallerRun.XXXXXX";
    NSString *root = [NSString stringWithUTF8String:mkdtemp(pattern)];
    NSString *folder = [root stringByAppendingPathComponent:@"Windows"];
    NSString *bin = [root stringByAppendingPathComponent:@"wine/bin"];
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtPath:bin withIntermediateDirectories:YES attributes:nil error:NULL];
    writeScript([bin stringByAppendingPathComponent:@"wineserver"], @"#!/bin/sh\necho \"$1\" > \"$WINEPREFIX/stopped\"\n");
    /* Hands over to a second process, as some installers do, and leaves a
       program running that was installed. */
    NSString *program = [folder stringByAppendingPathComponent:@"work.sh"];
    writeScript(program, @"#!/bin/sh\nsleep 1\necho done > \"$WINEPREFIX/second\"\n");
    writeScript([bin stringByAppendingPathComponent:@"wine"],
                @"#!/bin/sh\n\"$WINEPREFIX/work.sh\" &\necho \"$1\" > \"$WINEPREFIX/argument\"\nexit 194\n");
    BTPrefix *prefix = [[[BTPrefix alloc] initWithDirectory:folder
                                              wineDirectory:[root stringByAppendingPathComponent:@"wine"]] autorelease];
    BTInstallerRun *run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    NSError *error = nil;
    NSDate *start = [NSDate date];
    NSString *settings = [folder stringByAppendingPathComponent:@"user.reg"];
    [@"WINE REGISTRY Version 2\n" writeToFile:settings atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [[NSUserDefaults standardUserDefaults] setVolatileDomain:@{ @"GSScaleFactor": @"1.5" } forName:@"Test"];
    [[NSUserDefaults standardUserDefaults] setSearchList:@[ @"Test" ]];
    PASS([run runWithArguments:@[@"C:\\setup.exe"] folder:folder error:&error], "it runs");
    PASS([[NSString stringWithContentsOfFile:settings encoding:NSUTF8StringEncoding error:NULL]
             rangeOfString:@"\"LogPixels\"=dword:00000090"].length > 0, "in the size of the screen");
    PASS([fm fileExistsAtPath:[folder stringByAppendingPathComponent:@"second"]], "until the second process has ended");
    PASS(-[start timeIntervalSinceNow] >= 3 && -[start timeIntervalSinceNow] < 10, "and a little longer");
    PASS([run exitStatus] == 194, "its exit status is kept");
    PASS([fm fileExistsAtPath:[folder stringByAppendingPathComponent:@"stopped"]], "then the rest is ended");
    PASS([[BTProcessList commandLinesInPrefix:folder] count] == 0, "nothing is left in the list");

    writeScript([bin stringByAppendingPathComponent:@"wine"], @"#!/bin/sh\nexec sleep 3\n");
    run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:[prefix winePath]];
    [task setEnvironment:[prefix environmentWithBase:@{}]];
    [task launch];
    [NSThread sleepForTimeInterval:0.5];
    NSArray *lines = [BTProcessList commandLinesInPrefix:folder];
    PASS([lines count] == 1 && [[lines lastObject] isEqual:@"sleep 3"], "a process of this folder is found");
    PASS([[BTProcessList commandLinesInPrefix:[folder stringByAppendingString:@"2"]] count] == 0, "for no other folder");
    [run finish];
    [run runWithArguments:@[] folder:folder error:&error];
    [task waitUntilExit];

    /* wineserver -k ends what hangs, here with the number it left. */
    writeScript([bin stringByAppendingPathComponent:@"wineserver"], @"#!/bin/sh\nkill \"$(cat \"$WINEPREFIX/number\")\"\n");
    writeScript([bin stringByAppendingPathComponent:@"wine"], @"#!/bin/sh\necho $$ > \"$WINEPREFIX/number\"\n"
        @"echo \"$WINEDLLOVERRIDES\" > \"$WINEPREFIX/overrides\"\nexec sleep 40\n");
    run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    [run setLongestQuiet:4];
    start = [NSDate date];
    PASS([run runWithArguments:@[] folder:folder error:&error] && [run isStuck] && ![run succeededWithCodes:nil]
         && -[start timeIntervalSinceNow] < 15, "one that does nothing is ended");
    PASS([[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"overrides"]
                                    encoding:NSUTF8StringEncoding error:NULL] rangeOfString:@"powershell.exe,winedbg.exe=d"].length > 0,
         "installers do not see the PowerShell that does nothing");
    writeScript([bin stringByAppendingPathComponent:@"wineserver"], @"#!/bin/sh\nexit 0\n");
    writeScript([bin stringByAppendingPathComponent:@"wine"], @"#!/bin/sh\n"
        @"for i in 1 2 3 4 5 6 7 8; do head -c 100000 /dev/zero > \"$WINEPREFIX/file$i\"; sleep 1; done\n");
    run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    [run setLongestQuiet:4];
    PASS([run runWithArguments:@[] folder:folder error:&error] && ![run isStuck] && [run succeededWithCodes:nil],
         "one that writes files may take longer");
    PASS([fm removeItemAtPath:[bin stringByAppendingPathComponent:@"wine"] error:NULL]
         && ![run runWithArguments:@[] folder:folder error:&error] && error != nil, "a missing Wine is an error");
    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
