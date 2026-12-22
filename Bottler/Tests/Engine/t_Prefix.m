/* t_Prefix.m - paths, personal folders, text size and environment of one
   program's Windows folder, and what the launcher passes on; no Wine runs.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTLaunchArguments.h"
#import "BTPrefix.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = newTestFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Windows"];
    NSString *home = [NSString stringWithFormat:@"drive_c/users/%@", NSUserName()];
    BTPrefix *prefix = [[[BTPrefix alloc] initWithDirectory:folder wineDirectory:@"/opt/wine"] autorelease];
    NSError *error = nil;

    putPrefix(folder);
    NSString *program = [folder stringByAppendingPathComponent:@"drive_c/Program Files/P/p.exe"];
    PASS_EQUAL([prefix windowsPathForPath:program], @"C:\\Program Files\\P\\p.exe", "a path in the Windows folder");
    PASS_EQUAL([prefix windowsPathForPath:@"/home/me/a b.txt"], @"Z:\\home\\me\\a b.txt", "any other path");
    PASS_EQUAL([prefix pathForWindowsPath:@"c:\\PROGRAM files/p\\P.EXE"], program, "found without regard to case");
    PASS([prefix pathForWindowsPath:@"C:\\none.exe"] == nil && [prefix pathForWindowsPath:@"D:\\p.exe"] == nil
         && [prefix pathForWindowsPath:@""] == nil && [prefix pathForWindowsPath:nil] == nil,
         "nothing for what does not exist");

    NSString *document = putFile(root, @"my letter.txt", @"letter");
    NSArray *given = @[@"-GSFilePath", document, @"-autolaunch", @"YES", @"-NSHost", @"x", document,
                       @"/nonexistent", @"-GSOpenURL", @"https://example.org/", @"/S", @"-GSFilePath"];
    NSString *windowsDocument = [prefix windowsPathForPath:document];
    PASS_EQUAL(BTLaunchArguments(given, prefix),
               (@[windowsDocument, windowsDocument, @"/nonexistent", @"https://example.org/", @"/S"]),
               "documents become Windows paths, the desktop's own options go");

    NSDictionary *environment = [prefix environmentWithBase:@{ @"LANG": @"de_DE.UTF-8", @"WINEARCH": @"win32",
                                                               @"WINEPREFIX": @"/other" }];
    PASS([[environment objectForKey:@"WINEPREFIX"] isEqual:folder] && [environment objectForKey:@"WINEARCH"] == nil
         && [environment objectForKey:@"LC_ALL"] == nil, "a UTF-8 locale stays, settings for another Wine go");
    environment = [prefix environmentWithBase:@{ @"LANG": @"de_DE.UTF-8", @"LC_ALL": @"C" }];
    PASS_EQUAL([environment objectForKey:@"LC_ALL"], @"C.UTF-8", "a locale without UTF-8 is replaced");
    PASS_EQUAL([[prefix environmentWithBase:@{}] objectForKey:@"LC_ALL"], @"C.UTF-8", "as is a missing one");
    PASS(![prefix isRunning], "nothing is running");

    putFile(folder, @"user.reg", @"WINE REGISTRY Version 2\n\n[Control Panel\\\\Desktop] 1\n#time=1\n");
    PASS([prefix setDotsPerInch:192 error:&error]
         && [readFile([folder stringByAppendingPathComponent:@"user.reg"]) rangeOfString:@"\"LogPixels\"=dword:000000c0"].length > 0,
         "the text size is stored");

    putFile(folder, [home stringByAppendingPathComponent:@"Documents/Desktop.ini"], @"");
    putFile(folder, [home stringByAppendingPathComponent:@"Documents/Samples/one.txt"], @"sample");
    putFile(folder, [home stringByAppendingPathComponent:@"Desktop/P.lnk"], @"shortcut");
    NSDictionary *personal = @{ @"Documents": [root stringByAppendingPathComponent:@"Home/Documents"],
                                @"Desktop": [root stringByAppendingPathComponent:@"Home/Desktop"],
                                @"Videos": [root stringByAppendingPathComponent:@"Home/Movies"] };
    PASS([prefix linkPersonalFolders:personal error:&error], "personal folders can be linked");
    for (NSString *name in personal) {
        PASS_EQUAL(linkAt([[folder stringByAppendingPathComponent:home] stringByAppendingPathComponent:name]),
                   [personal objectForKey:name], "%s leads to the person's own", [name UTF8String]);
    }
    PASS_EQUAL(readFile([root stringByAppendingPathComponent:@"Home/Documents/Samples/one.txt"]), @"sample",
               "what an installer put there is kept");
    PASS([[fm contentsOfDirectoryAtPath:[personal objectForKey:@"Desktop"] error:NULL] count] == 0,
         "a shortcut does not reach the desktop");
    PASS([prefix linkPersonalFolders:personal error:&error]
         && readFile([root stringByAppendingPathComponent:@"Home/Documents/Samples/one.txt"]) != nil,
         "linking twice changes nothing");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
