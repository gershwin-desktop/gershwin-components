/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTPartInstaller.h"
#import "BTProgramFolder.h"
#import "BTDownload.h"
#import "BTTestFolder.h"
#import "../Unit/BTTestPE.h"
#import "BTManifest.h"
#import "BTTestZip.h"
#import "TestHTTPServer.h"
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

@interface BTPartInstaller (Zip)
+ (NSString *)fileToRun:(NSString *)path ofInstaller:(BTInstaller *)installer error:(NSError **)error;
@end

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

    /* A package of the list itself; the stand-in unpacks it to two libraries. */
    chmod([putFile(root, @"tools/cabextract", @"#!/bin/sh\nmkdir -p \"$4\"\ncp \"$5\" \"$4/basic.dll\"\n"
        @"echo old > \"$4/ole.dll\"\ngrep -q library \"$5\"\n") fileSystemRepresentation], 0755);
    TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler:
        ^NSData *(NSString *path, NSDictionary *headers) {
            (void)headers;
            return [[NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Length: 7\r\nConnection: close\r\n\r\n%@",
                [path hasPrefix:@"/good."] ? @"library" : @"damaged"] dataUsingEncoding:NSUTF8StringEncoding];
        }];
    BTPartMatch *(^part)(NSString *, NSString *) = ^BTPartMatch *(NSString *file, NSString *content) {
        NSString *rules = [NSString stringWithFormat:@"( { Family = Basic; Title = \"Basic runtime\"; Download = { "
            @"URL = \"%@/%@\"; SHA256 = \"%@\"; Size = 7; Files = (\"basic.dll\"); }; } )", [server base], file,
            [BTDownload sha256OfData:[content dataUsingEncoding:NSUTF8StringEncoding]]];
        return [[BTPartMatcher matcherWithScriptPath:fixture rulesPath:putFile(root, @"download.plist", rules) error:NULL]
            matchForFile:@"basic.dll" architecture:BTArchitectureX86];
    };
    NSString *system = [prefixPath stringByAppendingPathComponent:@"drive_c/windows/syswow64"];
    PASS(![installer installPart:part(@"bad.exe", @"library") inPrefix:prefix error:&error]
         && [error code] == BTDownloadErrorChecksum && readFile([system stringByAppendingPathComponent:@"basic.dll"]) == nil,
         "a package with another checksum is refused");
    PASS(![installer installPart:part(@"bad.exe", @"damaged") inPrefix:prefix error:&error]
         && [[error localizedDescription] rangeOfString:@"Basic runtime"].length > 0
         && readFile([system stringByAppendingPathComponent:@"basic.dll"]) == nil, "one that cannot be unpacked is named");
    PASS([installer installPart:part(@"good.exe", @"library") inPrefix:prefix error:&error], "a package is installed");
    PASS_EQUAL(readFile([system stringByAppendingPathComponent:@"basic.dll"]), @"library", "its library is there");
    PASS(readFile([system stringByAppendingPathComponent:@"ole.dll"]) == nil, "but nothing the rule does not name");

    /* The stand-in for Wine unpacks a package of Windows Installer as that one
       does, into a folder and with the names of the package. */
    chmod([putFile(root, @"wine/bin/wine", @"#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$WINEPREFIX/calls\"\n"
        @"if [ \"$1\" = msiexec ]; then mkdir SYSTEM; echo control > SYSTEM/Basic.DLL; fi\n") fileSystemRepresentation], 0755);
    putFile(prefixPath, @"user.reg", @"WINE REGISTRY Version 2\n");
    NSMutableDictionary *download = [NSMutableDictionary dictionaryWithDictionary:[part(@"good.msi", @"library") download]];
    [download setObject:@"YES" forKey:@"Register"];
    [[NSFileManager defaultManager] removeItemAtPath:[system stringByAppendingPathComponent:@"basic.dll"] error:NULL];
    NSString *rules = putFile(root, @"controls.plist", [@[@{ @"Family": @"Controls", @"Title": @"Basic controls",
        @"Download": download }] description]);
    BTPartMatch *controls = [[BTPartMatcher matcherWithScriptPath:fixture rulesPath:rules error:NULL]
        matchForFile:@"basic.dll" architecture:BTArchitectureX86];
    PASS([installer installPart:controls inPrefix:prefix error:&error], "a package of Windows Installer is installed");
    PASS_EQUAL(readFile([system stringByAppendingPathComponent:@"basic.dll"]), @"control\n",
               "its library is there, however the package spells it");
    NSString *calls = readFile([prefixPath stringByAppendingPathComponent:@"calls"]);
    PASS([calls hasPrefix:@"msiexec /a Z:\\"] && [calls rangeOfString:@"good.msi /qn TARGETDIR=Z:\\"].length > 0,
         "it was only unpacked");
    PASS([calls hasSuffix:@"regsvr32 /s C:\\windows\\syswow64\\basic.dll\n"], "and its library registered");
    [server release];

    NSString *list = @"PackageIdentifier: Some.Sound\nPackageVersion: 1.0\nPackageLocale: en-US\nPublisher: Some\n"
        @"PackageName: Sound\nLicense: Free\nShortDescription: Sound\nInstallerType: zip\nNestedInstallerType: exe\n"
        @"NestedInstallerFiles:\n- RelativeFilePath: files\\sound.exe\nInstallers:\n- Architecture: x86\n"
        @"  InstallerUrl: https://example.com/sound.zip\n"
        @"  InstallerSha256: 0000000000000000000000000000000000000000000000000000000000000000\n"
        @"ManifestType: singleton\nManifestVersion: 1.6.0\n";
    BTInstaller *zipped = [[BTManifest manifestWithData:[list dataUsingEncoding:NSUTF8StringEncoding] error:&error]
        bestInstallerForLanguage:nil];
    PASS_EQUAL([zipped type], @"zip", "a package of the list in a zip file");
    NSString *zip = [root stringByAppendingPathComponent:@"sound.zip"];
    [testZip(@[@"files/sound.exe", @"installer", @"readme.txt", @"read"], 0) writeToFile:zip atomically:NO];
    PASS_EQUAL(readFile([BTPartInstaller fileToRun:zip ofInstaller:zipped error:&error]), @"installer",
               "the installer inside is the one to run");
    [testZip(@[@"readme.txt", @"read"], 0) writeToFile:zip atomically:NO];
    error = nil;
    PASS([BTPartInstaller fileToRun:zip ofInstaller:zipped error:&error] == nil && error != nil, "without it that is an error");
    putFile(root, @"sound.zip", @"no zip file");
    error = nil;
    PASS([BTPartInstaller fileToRun:zip ofInstaller:zipped error:&error] == nil && error != nil, "and so is a damaged file");

    /* One of the controls is itself a program in Visual Basic. */
    NSString *program = [root stringByAppendingPathComponent:@"program"];
    [[NSFileManager defaultManager] createDirectoryAtPath:program withIntermediateDirectories:YES attributes:nil error:NULL];
    NSMutableData *basic = BTTestPE(@{ @"imports": @[@"msvbvm60.dll"] });
    [basic appendBytes:"\0MSCOMCTL.OCX" length:14];
    [basic writeToFile:[program stringByAppendingPathComponent:@"basic.exe"] atomically:NO];
    putFile(root, @"dlls/i386-windows/user32.dll", @"");
    putFile(root, @"dlls/x86_64-windows/user32.dll", @"");
    NSArray *missing = [[BTProgramFolder folderWithPath:program error:NULL]
        missingFilesWithWineFolder:[root stringByAppendingPathComponent:@"dlls"] prefix:nil searchFolders:nil error:NULL];
    BTPartInstaller *shipped = [[[BTPartInstaller alloc] initWithScriptPath:script
        rulesPath:[[fixture stringByDeletingLastPathComponent]
            stringByAppendingPathComponent:@"../../../Resources/PartRules.plist"]
        cacheDirectory:cache error:&error] autorelease];
    PASS_EQUAL([[shipped partsForMissingFiles:missing] valueForKey:@"title"],
               (@[@"Visual Basic 6 runtime", @"Visual Basic 6 controls"]), "the runtime comes before the controls");

    [installer release];
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
