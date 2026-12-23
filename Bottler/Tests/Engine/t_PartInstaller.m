/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTPartInstaller.h"
#import "BTTestFolder.h"
#include <stdlib.h>
#include <sys/stat.h>

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *root = newTestFolder();
    NSError *error = nil;
    /* Stand-ins for the tools and for Wine, which only have to be there. */
    for (NSString *name in @[@"tools/cabextract", @"tools/unzip", @"wine/bin/wine", @"wine/bin/wineserver"]) {
        chmod([putFile(root, name, @"#!/bin/sh\nexit 0\n") fileSystemRepresentation], 0755);
    }
    NSString *path = [NSString stringWithFormat:@"%@/tools:%s", root, getenv("PATH")];
    setenv("PATH", [path UTF8String], 1);

    NSString *fixture = [[[NSString stringWithUTF8String:__FILE__] stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"../Unit/Fixtures/parts.sh"];
    NSString *script = putFile(root, @"script", [readFile(fixture) stringByAppendingString:
        @"\necho \"$@\" > \"$WINEPREFIX/called\"\ntest \"$2\" != broken\n"]);
    NSString *prefixPath = [root stringByAppendingPathComponent:@"prefix"];
    putPrefix(prefixPath);
    BTPrefix *prefix = [[[BTPrefix alloc] initWithDirectory:prefixPath
        wineDirectory:[root stringByAppendingPathComponent:@"wine"]] autorelease];
    BTPartInstaller *installer = [[BTPartInstaller alloc] initWithScriptPath:script
        rulesPath:putFile(root, @"rules.plist", @"()")
        cacheDirectory:[root stringByAppendingPathComponent:@"cache"] error:&error];

    PASS([installer installPart:[BTPartMatch matchWithTitle:@"The Net" entry:@"net" megabytes:1]
                       inPrefix:prefix error:&error], "a part is installed");
    PASS_EQUAL(readFile([prefixPath stringByAppendingPathComponent:@"called"]), @"-q net win10\n",
               "and the version of Windows is set back");
    PASS(![installer installPart:[BTPartMatch matchWithTitle:@"The Broken" entry:@"broken" megabytes:1]
                        inPrefix:prefix error:&error]
         && [[error localizedDescription] rangeOfString:@"The Broken"].length > 0, "a failure names the part");

    [installer release];
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
