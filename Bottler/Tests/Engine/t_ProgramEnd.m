/* t_ProgramEnd.m - which processes end when all Windows programs are ended.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTProcessList.h"
#import "BTProgramEnd.h"
#import "BTTestFolder.h"

#include <signal.h>
#include <unistd.h>

/* Copies of sleep, which run under the name of their file. */
static NSTask *started(NSString *folder, NSString *name)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = [folder stringByAppendingPathComponent:name];
    [fm createDirectoryAtPath:[path stringByDeletingLastPathComponent] withIntermediateDirectories:YES
                   attributes:nil error:NULL];
    [fm copyItemAtPath:[@"/bin/sleep" stringByResolvingSymlinksInPath] toPath:path error:NULL];
    NSTask *task = [NSTask launchedTaskWithLaunchPath:path arguments:@[@"60"]];
    /* Until then it is still this test. */
    for (int i = 0; i < 100 && ![[[BTProcessList executableOfProcess:@([task processIdentifier])]
                                     lastPathComponent] isEqual:[name lastPathComponent]]; i++) {
        usleep(20000);
    }
    return task;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *root = newTestFolder();
    NSString *support = [root stringByAppendingPathComponent:@"Layers/1-7"];

    PASS_EQUAL([BTProgramEnd programNameInCommandLine:@"C:\\Program Files\\Pad\\Pad 2.exe C:\\a.txt"], @"Pad 2",
               "a program by its name");
    PASS_EQUAL([BTProgramEnd programNameInCommandLine:@"/opt/wine/bin/wine /home/me/setup.EXE /S"], @"setup",
               "also with a path of this system");
    PASS([BTProgramEnd programNameInCommandLine:@"C:\\windows\\system32\\services.exe"] == nil
         && [BTProgramEnd programNameInCommandLine:@"/opt/wine/bin/wineserver"] == nil, "helpers have none");

    PASS([BTProgramEnd isWineAtPath:@"/opt/wine/lib/wine/x86_64-unix/wine-preloader"]
         && [BTProgramEnd isWineAtPath:@"/usr/lib/wine/wineserver64"]
         && [BTProgramEnd isWineAtPath:@"/opt/wine/bin/wine (deleted)"], "loader and server of any Wine");
    PASS(![BTProgramEnd isWineAtPath:@"/home/wine/editor"] && ![BTProgramEnd isWineAtPath:@"/usr/bin/winetricks"]
         && ![BTProgramEnd isWineAtPath:@"/opt/other/loader"] && ![BTProgramEnd isWineAtPath:nil],
         "nothing that only sounds like it");
    putFile(support, @"layers.conf", @"");
    PASS([BTProgramEnd isWineAtPath:[support stringByAppendingPathComponent:@"loader"]], "the loader of the layers");

    if ([BTProgramEnd isAnythingRunning]) {
        printf("SKIP: Windows programs of this user are running, and the test would end them\n");
    } else {
        NSTask *server = started(root, @"bin/wineserver");
        NSTask *program = started(root, @"bin/wine-preloader");
        NSTask *layered = started(support, @"loader");
        NSTask *other = started(root, @"wine/editor");
        PASS([BTProgramEnd isAnythingRunning], "they are noticed");
        PASS([[BTProgramEnd endAll] count] == 0, "none is left");
        for (NSTask *task in @[server, program, layered]) {
            [task waitUntilExit];
            PASS([task terminationStatus] == SIGKILL, "%s was ended at once", [[task launchPath] UTF8String]);
        }
        PASS([other isRunning], "another program goes on");
        [other terminate];
        [other waitUntilExit];
        PASS(![BTProgramEnd isAnythingRunning], "nothing runs any more");
    }

    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
