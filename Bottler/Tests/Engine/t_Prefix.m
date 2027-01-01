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
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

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

    putFile(folder, @"system.reg", @"WINE REGISTRY Version 2\n\n[System\\\\ControlSet001\\\\Control\\\\Session Manager\\\\Environment] 1\n"
        @"\"PATH\"=str(2):\"%SystemRoot%\\\\system32;C:\\\\program files\\\\P;C:\\\\none\"\n");
    PASS_EQUAL([prefix searchFolders], (@[[program stringByDeletingLastPathComponent]]),
               "a folder that an installer added to the search path");

    NSString *document = putFile(root, @"my letter.txt", @"letter");
    NSArray *given = @[@"-GSFilePath", document, @"-autolaunch", @"YES", @"-NSHost", @"x", document,
                       @"/nonexistent", @"-GSOpenURL", @"https://example.org/", @"/S", @"-GSFilePath"];
    NSString *windowsDocument = [prefix windowsPathForPath:document];
    PASS_EQUAL(BTLaunchArguments(given, nil, prefix),
               (@[windowsDocument, windowsDocument, @"/nonexistent", @"https://example.org/", @"/S"]),
               "documents become Windows paths, the desktop's own options go");
    PASS_EQUAL(BTLaunchArguments(@[@"-GSFilePath", document, @"-GSFilePath", @"/a.pdf"],
                                 @{ @"txt": @[@"--read", @"file=%1"] }, prefix),
               (@[@"--read", [@"file=" stringByAppendingString:windowsDocument], @"Z:\\a.pdf"]),
               "a document is opened the way the program asked for");

    NSDictionary *environment = [prefix environmentWithBase:@{ @"LANG": @"de_DE.UTF-8", @"WINEARCH": @"win32",
                                                               @"QT_QPA_PLATFORMTHEME": @"gad", @"QT_PLUGIN_PATH": @"/modules",
                                                               @"WINEPREFIX": @"/other" }];
    PASS([[environment objectForKey:@"WINEPREFIX"] isEqual:folder] && [environment objectForKey:@"WINEARCH"] == nil
         && [environment objectForKey:@"LC_ALL"] == nil, "a UTF-8 locale stays, settings for another Wine go");
    PASS([environment objectForKey:@"QT_QPA_PLATFORMTHEME"] == nil && [environment objectForKey:@"QT_PLUGIN_PATH"] == nil,
         "nor do the desktop's modules for Qt");
    PASS_EQUAL(BTNativeMenuArguments(putFile(folder, @"qt.exe", @"MZ ?addMenu@QMenuBar@@QEAAX")),
               (@[@"-platform", @"windows:menus=native"]), "a Qt menu bar becomes one of Windows");
    PASS_EQUAL(BTNativeMenuArguments(putFile(folder, @"other.exe", @"MZ QWidget")), @[], "others get no argument");
    environment = [prefix environmentWithBase:@{ @"LANG": @"de_DE.UTF-8", @"LC_ALL": @"C" }];
    PASS_EQUAL([environment objectForKey:@"LC_ALL"], @"C.UTF-8", "a locale without UTF-8 is replaced");
    PASS_EQUAL([environment objectForKey:@"WINEDLLOVERRIDES"], @"winemenubuilder.exe=d", "Wine makes no menu entries");
    [prefix setHiddenLibraries:@[@"speech", @"fax"]];
    PASS_EQUAL([[prefix environmentWithBase:@{}] objectForKey:@"WINEDLLOVERRIDES"],
               @"winemenubuilder.exe,speech,fax=d", "libraries can be hidden");
    [prefix setHiddenLibraries:nil];
    PASS_EQUAL([[prefix environmentWithBase:@{}] objectForKey:@"LC_ALL"], @"C.UTF-8", "as is a missing one");
    PASS(![prefix isRunning], "nothing is running");

    /* As Wine makes it. */
    NSString *devices = [folder stringByAppendingPathComponent:@"dosdevices"];
    [fm createDirectoryAtPath:devices withIntermediateDirectories:YES attributes:nil error:NULL];
    symlink("../drive_c", [[devices stringByAppendingString:@"/c:"] fileSystemRepresentation]);
    PASS([prefix prepareDrivesWithError:&error], "the drives can be made");
    NSString *drives = linkAt(devices);
    PASS([drives hasPrefix:@"/tmp/"], "outside of the application");
    PASS_EQUAL(linkAt([drives stringByAppendingString:@"/c:"]), [folder stringByAppendingPathComponent:@"drive_c"],
               "drive C is the application's own");
    PASS_EQUAL(linkAt([drives stringByAppendingString:@"/z:"]), @"/", "drive Z is everything");
    NSString *moved = [root stringByAppendingPathComponent:@"Moved"];
    [fm moveItemAtPath:folder toPath:moved error:NULL];
    BTPrefix *other = [[[BTPrefix alloc] initWithDirectory:moved wineDirectory:@"/opt/wine"] autorelease];
    PASS([other prepareDrivesWithError:&error]
         && [linkAt([drives stringByAppendingString:@"/c:"]) isEqual:[moved stringByAppendingPathComponent:@"drive_c"]],
         "a moved application is followed");
    NSString *copy = [root stringByAppendingPathComponent:@"Copy"];
    [fm copyItemAtPath:moved toPath:copy error:NULL];
    BTPrefix *second = [[[BTPrefix alloc] initWithDirectory:copy wineDirectory:@"/opt/wine"] autorelease];
    PASS([second prepareDrivesWithError:&error]
         && ![linkAt([copy stringByAppendingPathComponent:@"dosdevices"]) isEqual:drives]
         && [linkAt([drives stringByAppendingString:@"/c:"]) hasPrefix:moved], "a copy has its own drives");
    PASS([fm removeItemAtPath:copy error:NULL] && ![fm fileExistsAtPath:copy], "and can be removed");
    [fm moveItemAtPath:moved toPath:folder error:NULL];

    putFile(folder, @"user.reg", @"WINE REGISTRY Version 2\n\n[Control Panel\\\\Desktop] 1\n#time=1\n");
    PASS([prefix setDotsPerInch:192 error:&error]
         && [readFile([folder stringByAppendingPathComponent:@"user.reg"]) rangeOfString:@"\"LogPixels\"=dword:000000c0"].length > 0,
         "the text size is stored");
    PASS([prefix addUserSettings:@"\n[Software\\\\Test]\n\"One\"=\"1\"\n" error:&error]
         && [readFile([folder stringByAppendingPathComponent:@"user.reg"]) hasSuffix:@"\n\n[Software\\\\Test]\n\"One\"=\"1\"\n"]
         && [readFile([folder stringByAppendingPathComponent:@"user.reg"]) hasPrefix:@"WINE REGISTRY"],
         "a section is added");

    putFile(folder, [home stringByAppendingPathComponent:@"Documents/Desktop.ini"], @"");
    putFile(folder, [home stringByAppendingPathComponent:@"Documents/Samples/one.txt"], @"sample");
    putFile(folder, [home stringByAppendingPathComponent:@"Desktop/P.lnk"], @"shortcut");
    putFile(folder, [home stringByAppendingPathComponent:@"Documents/P/new"], @"new");
    putFile(folder, [home stringByAppendingPathComponent:@"Documents/P/kept"], @"installer's");
    putFile(root, @"Home/Documents/P/kept", @"mine");
    [fm createDirectoryAtPath:[folder stringByAppendingPathComponent:[home stringByAppendingPathComponent:@"Documents/Shots"]]
        withIntermediateDirectories:YES attributes:nil error:NULL];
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
    PASS([readFile([root stringByAppendingPathComponent:@"Home/Documents/P/new"]) isEqual:@"new"]
         && [readFile([root stringByAppendingPathComponent:@"Home/Documents/P/kept"]) isEqual:@"mine"],
         "folders are joined, the person's files stay");
    PASS(![fm fileExistsAtPath:[root stringByAppendingPathComponent:@"Home/Documents/Shots"]],
         "empty folders are not brought");
    PASS([[fm contentsOfDirectoryAtPath:[personal objectForKey:@"Desktop"] error:NULL] count] == 0,
         "a shortcut does not reach the desktop");
    PASS([prefix linkPersonalFolders:personal error:&error]
         && readFile([root stringByAppendingPathComponent:@"Home/Documents/Samples/one.txt"]) != nil,
         "linking twice changes nothing");

    [fm removeItemAtPath:root error:NULL];
    START_SET("a running Wine, seen by programs that number devices differently")
        NSString *place = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_Prefix-running-%d", getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:place withIntermediateDirectories:YES
                                                   attributes:nil error:NULL];
        struct stat info;
        stat([place fileSystemRepresentation], &info);
        NSString *server = [NSString stringWithFormat:@"/tmp/.wine-%u/server-ff0b-%llx", (unsigned)getuid(),
                            (unsigned long long)info.st_ino];
        [[NSFileManager defaultManager] createDirectoryAtPath:server withIntermediateDirectories:YES
                                                   attributes:nil error:NULL];
        NSString *lockFile = putFile(server, @"lock", @"");
        BTPrefix *running = [[[BTPrefix alloc] initWithDirectory:place wineDirectory:@"/opt/wine"] autorelease];
        PASS(![running isRunning], "a lock that nobody holds");

        /* As Wine's server does, from another process. */
        int held[2], done[2];
        PASS(pipe(held) == 0 && pipe(done) == 0, "pipes");
        pid_t child = fork();
        if (child == 0) {
            int file = open([lockFile fileSystemRepresentation], O_RDWR);
            struct flock lock = { .l_type = F_WRLCK, .l_whence = SEEK_SET, .l_len = 1 };
            char answer = fcntl(file, F_SETLK, &lock) == 0;
            close(done[1]);
            if (write(held[1], &answer, 1) == 1) {
                (void)read(done[0], &answer, 1);
            }
            _exit(0);
        }
        char answer = 0;
        PASS(read(held[0], &answer, 1) == 1 && answer == 1, "the lock is held");
        PASS([running isRunning], "Wine runs");
        close(done[1]);
        waitpid(child, NULL, 0);
        close(done[0]);
        close(held[0]);
        close(held[1]);
        [[NSFileManager defaultManager] removeItemAtPath:server error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:place error:NULL];
    END_SET("a running Wine, seen by programs that number devices differently")

    START_SET("Wine that does not start")
        NSString *wine = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_Prefix-wine-%d", getpid()]];
        NSString *place = [wine stringByAppendingPathComponent:@"prefix"];
        for (NSString *name in @[@"wine", @"wineserver"]) {
            NSString *program = putFile(wine, [@"bin/" stringByAppendingString:name],
                [name isEqual:@"wine"] ? @"#!/bin/sh\nexit 127\n" : @"#!/bin/sh\nexit 0\n");
            [[NSFileManager defaultManager] setAttributes:@{ NSFilePosixPermissions: @0755 }
                                             ofItemAtPath:program error:NULL];
        }
        BTPrefix *broken = [[[BTPrefix alloc] initWithDirectory:place wineDirectory:wine] autorelease];
        NSError *reason = nil;
        PASS(![broken createWithError:&reason], "no Windows folder is made");
        PASS([[reason localizedDescription] rangeOfString:@"Wine"].length > 0
             && [[reason localizedDescription] rangeOfString:@"127"].length > 0,
             "the message says that Wine failed, and how");
        [[NSFileManager defaultManager] removeItemAtPath:wine error:NULL];
    END_SET("Wine that does not start")

    [pool release];
    return 0;
}
