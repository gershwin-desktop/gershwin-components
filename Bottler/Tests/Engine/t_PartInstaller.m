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
#include <unistd.h>

int main(int argc, char **argv)
{
    (void)argc;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    /* Foundation reads the PATH once, when the program starts. */
    if (getenv("TEST_TOOLS") == NULL) {
        NSString *tools = newTestFolder();
        setenv("TEST_TOOLS", [tools fileSystemRepresentation], 1);
        setenv("PATH", [[NSString stringWithFormat:@"%@/tools:%s", tools, getenv("PATH")] UTF8String], 1);
        execv(argv[0], argv);
        return 1;
    }
    NSString *root = [NSString stringWithUTF8String:getenv("TEST_TOOLS")];
    NSError *error = nil;
    /* Stand-ins for the tools and for Wine, which only have to be there. */
    for (NSString *name in @[@"tools/cabextract", @"tools/unzip", @"wine/bin/wine", @"wine/bin/wineserver"]) {
        chmod([putFile(root, name, @"#!/bin/sh\nexit 0\n") fileSystemRepresentation], 0755);
    }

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

    NSArray *parts = @[[BTPartMatch matchWithTitle:@"The Net" entry:@"net" megabytes:5],
                       [BTPartMatch matchWithTitle:@"The Font" entry:@"font" megabytes:2]];
    NSArray *own = @[@"Microsoft.VCRedist.2015+.x64"];
    NSString *cache = [root stringByAppendingPathComponent:@"other"];
    PASS([BTPartInstaller downloadSizeOfParts:parts packages:own cacheDirectory:cache] == 7000000,
         "what known parts download; Wine has its own of the package");
    putFile(cache, @"winetricks/net/setup.exe", @"");
    PASS([BTPartInstaller downloadSizeOfParts:parts packages:own cacheDirectory:cache] == 2000000,
         "one of them is here already");

    [installer release];
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
