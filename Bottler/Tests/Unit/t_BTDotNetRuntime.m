/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTDotNetRuntime.h"
#import "BTTestPE.h"

#include <stdlib.h>

static NSString *root;

static NSString *settings(NSString *frameworks)
{
    return [NSString stringWithFormat:@"{ \"runtimeOptions\": { \"tfm\": \"net10.0\", %@ } }", frameworks];
}

static void put64(NSMutableData *data, uint64_t value)
{
    BTPut32(data, (uint32_t)value);
    BTPut32(data, (uint32_t)(value >> 32));
}

/* A program of one file as .NET packs it: the settings, then the list. */
static NSData *packed(NSData *program, NSData *text, uint32_t version, uint64_t claimedSize)
{
    static const uint8_t mark[32] = {
        0x8b, 0x12, 0x02, 0xb9, 0x6a, 0x61, 0x20, 0x38, 0x72, 0x7b, 0x93, 0x02, 0x14, 0xd7, 0xa0, 0x32,
        0x13, 0xf5, 0xb9, 0xe6, 0xef, 0xae, 0x33, 0x18, 0xee, 0x3b, 0x2d, 0xce, 0x24, 0xb3, 0x6a, 0xae
    };
    NSMutableData *data = [NSMutableData dataWithData:program];
    uint64_t start = [data length] + 8 + sizeof(mark);
    put64(data, start + [text length]);
    [data appendBytes:mark length:sizeof(mark)];
    [data appendData:text];
    BTPut32(data, version);
    BTPut32(data, 0);
    BTPut32(data, 1);
    [data appendBytes:"\x04" "name" length:5];
    put64(data, 0);
    put64(data, 0);
    put64(data, start);
    put64(data, claimedSize);
    put64(data, 0);
    return data;
}

static NSArray *needs(NSData *program, NSString *text)
{
    NSString *path = [root stringByAppendingPathComponent:@"Pad.exe"];
    NSString *beside = [root stringByAppendingPathComponent:@"Pad.runtimeconfig.json"];
    [program writeToFile:path atomically:YES];
    [[NSFileManager defaultManager] removeItemAtPath:beside error:NULL];
    [text writeToFile:beside atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    return [BTDotNetRuntime runtimesOfProgramAtPath:path];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char pattern[] = "/tmp/t_BTDotNetRuntime.XXXXXX";
    root = [NSString stringWithUTF8String:mkdtemp(pattern)];
    NSData *program = BTTestPE(@{});
    NSString *core = @"{ \"name\": \"Microsoft.NETCore.App\", \"version\": \"10.0.0\" }";
    NSString *desktop = @"{ \"name\": \"Microsoft.WindowsDesktop.App\", \"version\": \"8.1.2\" }";
    NSString *web = @"{ \"name\": \"Microsoft.AspNetCore.App\", \"version\": \"3.1.0\" }";

    NSString *one = settings([@"\"framework\": " stringByAppendingString:core]);
    NSArray *found = needs(program, one);
    PASS([found count] == 1, "one runtime beside the program");
    PASS_EQUAL([[found lastObject] wingetIdentifier], @"Microsoft.DotNet.Runtime.10", "its package");
    PASS_EQUAL([[found lastObject] title], @".NET 10 runtime", "its name for the person");
    found = needs(program, settings([NSString stringWithFormat:@"\"frameworks\": [%@, %@]", core, desktop]));
    PASS([found count] == 1 && [[[found lastObject] wingetIdentifier] isEqual:@"Microsoft.DotNet.DesktopRuntime.8"],
         "the one for desktop programs brings the core along");
    BTDotNetRuntime *runtime = [found lastObject];
    found = needs(program, settings([NSString stringWithFormat:@"\"frameworks\": [%@]", web]));
    PASS_EQUAL([found valueForKey:@"wingetIdentifier"],
               (@[@"Microsoft.DotNet.Runtime.3_1", @"Microsoft.DotNet.AspNetCore.3_1"]), "the one for web programs does not");
    PASS([needs(program, settings([NSString stringWithFormat:@"\"includedFrameworks\": [%@]", core])) count] == 0,
         "nothing when the program brings it along");
    PASS([needs(program, nil) count] == 0, "nothing for any other program");
    PASS([needs(program, @"{ \"runtimeOptions\": [1") count] == 0
         && [needs(program, @"[\"runtimeOptions\"]") count] == 0
         && [needs(program, settings(@"\"framework\": 5, \"frameworks\": [1, {}]")) count] == 0, "nothing from damaged settings");

    NSData *text = [one dataUsingEncoding:NSUTF8StringEncoding];
    found = needs(packed(program, text, 6, [text length]), nil);
    PASS([found count] == 1 && [[[found lastObject] wingetIdentifier] isEqual:@"Microsoft.DotNet.Runtime.10"],
         "settings inside of the program");
    PASS([needs(packed(program, text, 1, [text length]), nil) count] == 0, "the oldest form had no place for them");
    PASS([needs(packed(program, text, 6, [text length] + 5000), nil) count] == 0
         && [needs(packed(program, text, 6, UINT64_MAX), nil) count] == 0, "a size beyond the file");
    NSData *whole = packed(program, text, 6, [text length]);
    /* The last eight bytes are flags that nobody reads. */
    BOOL survived = YES;
    for (NSUInteger length = [program length]; length < [whole length] - 8; length++) {
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        survived = survived && [needs([whole subdataWithRange:NSMakeRange(0, length)], nil) count] == 0;
        [inner release];
    }
    PASS(survived, "nothing from a file cut short anywhere");

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = [root stringByAppendingPathComponent:[runtime architecture] == BTArchitectureX86
        ? @"Program Files (x86)/dotnet/shared/Microsoft.WindowsDesktop.App" : @"Program Files/dotnet/shared/Microsoft.WindowsDesktop.App"];
    for (NSString *version in @[@"9.2.0", @"8.0.20"]) {
        [fm createDirectoryAtPath:[folder stringByAppendingPathComponent:version] withIntermediateDirectories:YES
                       attributes:nil error:NULL];
    }
    PASS(![runtime isInstalledOnDrive:root], "neither an older one nor the next major version will do");
    [fm createDirectoryAtPath:[folder stringByAppendingPathComponent:@"8.3.0"] withIntermediateDirectories:YES
                   attributes:nil error:NULL];
    PASS([runtime isInstalledOnDrive:root], "a later one will");
    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
