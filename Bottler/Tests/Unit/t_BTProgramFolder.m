/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTProgramFolder.h"
#import "BTTestPE.h"

static NSString *base;

static NSString *At(NSString *path)
{
    return [base stringByAppendingPathComponent:path];
}

static void Write(NSString *path, NSData *data)
{
    [[NSFileManager defaultManager] createDirectoryAtPath:[At(path) stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [data writeToFile:At(path) atomically:NO];
}

static NSArray *L(NSString *names)
{
    return [names length] == 0 ? [NSArray array] : [names componentsSeparatedByString:@" "];
}

static NSData *PE(BOOL is64, BOOL library, NSString *imports, NSString *delayed)
{
    return BTTestPE([NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInt:is64 ? 0x8664 : 0x14c], @"machine",
        [NSNumber numberWithInt:library ? 0x2000 : 0], @"characteristics",
        L(imports), @"imports", L(delayed), @"delayed", nil]);
}

static NSString *Listed(NSArray *missing)
{
    NSMutableArray *names = [NSMutableArray array];
    for (BTMissingFile *file in missing)
    {
        [names addObject:[NSString stringWithFormat:@"%@:%@", [file fileName],
                                   BTArchitectureName([file architecture])]];
    }
    return [names componentsJoinedByString:@" "];
}

static BTMissingFile *Missing(NSArray *missing, NSString *name)
{
    for (BTMissingFile *file in missing)
    {
        if ([[file fileName] isEqualToString:name])
        {
            return file;
        }
    }
    return nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    base = [[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_BTProgramFolder-%d", [[NSProcessInfo processInfo] processIdentifier]]] retain];

    Write(@"wine/i386-windows/kernel32.dll", [NSData data]);
    Write(@"wine/i386-windows/only32.dll", [NSData data]);
    Write(@"wine/x86_64-windows/kernel32.dll", [NSData data]);
    Write(@"wine/x86_64-windows/WinSpool.drv", [NSData data]);

    START_SET("A program folder")
        Write(@"app/Main.exe", PE(YES, NO, @"KERNEL32.dll winspool.drv engine.dll api-ms-win-core-file-l1-1-0.dll ext-ms-win-x.dll runtime.dll only32.dll", @"late.dll"));
        Write(@"app/bin/Engine.DLL", PE(YES, YES, @"kernel32.dll deep.dll package.bpl", @""));
        Write(@"app/bin/package.bpl", PE(YES, YES, @"kernel32.dll", @""));
        Write(@"app/plugins/extra.dll", PE(YES, YES, @"kernel32.dll plugin-only.dll runtime.dll", @""));
        Write(@"app/setup/helper.exe", PE(NO, NO, @"kernel32.dll only32.dll engine.dll control.ocx", @""));
        Write(@"app/old.exe", [@"MZ" dataUsingEncoding:NSASCIIStringEncoding]);
        Write(@"app/driver.dll", BTTestPE([NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInt:0x8664], @"machine", [NSNumber numberWithInt:1], @"subsystem",
            L(@"ntoskrnl.exe"), @"imports", nil]));
        Write(@"app/readme.html", [NSData data]);
        [[NSFileManager defaultManager] createSymbolicLinkAtPath:At(@"app/loop") pathContent:base];

        NSError *error = nil;
        BTProgramFolder *folder = [BTProgramFolder folderWithPath:At(@"app") error:&error];
        PASS(folder != nil, "is read");
        PASS_EQUAL([folder programPaths], L(@"Main.exe setup/helper.exe"), "programs, with their folders");
        PASS([[folder files] count] == 5, "libraries too, but nothing behind a link");
        PASS([[folder unreadable] objectForKey:@"old.exe"] != nil, "files of other systems are listed apart");

        NSArray *missing = [folder missingFilesWithWineFolder:At(@"wine") prefix:nil searchFolders:nil error:&error];
        PASS_EQUAL(Listed(missing), @"control.ocx:x86 engine.dll:x86 deep.dll:x86_64 late.dll:x86_64 "
                   @"only32.dll:x86_64 plugin-only.dll:x86_64 runtime.dll:x86_64",
                   "what is missing, each architecture by itself");
        BTMissingFile *file = Missing(missing, @"runtime.dll");
        PASS_EQUAL([file loadedBy], L(@"Main.exe plugins/extra.dll"), "who asks for it");
        PASS([file isNeededByProgram] && ![file isOnlyDelayed], "a program cannot start without it");
        file = Missing(missing, @"deep.dll");
        PASS([file isNeededByProgram], "also when one of its libraries asks");
        file = Missing(missing, @"plugin-only.dll");
        PASS(![file isNeededByProgram], "but not when only a plug-in does");
        file = Missing(missing, @"late.dll");
        PASS([file isOnlyDelayed] && ![file isNeededByProgram], "delayed ones are told apart");
        PASS_EQUAL([file delayedBy], L(@"Main.exe"), "with who asks");
    END_SET("A program folder")

    START_SET("What the installer put into the system folders")
        BTProgramFolder *folder = [BTProgramFolder folderWithPath:At(@"app") error:NULL];
        Write(@"prefix/drive_c/windows/syswow64/Control.ocx", [NSData data]);
        Write(@"prefix/drive_c/windows/system32/Runtime.dll", [NSData data]);
        Write(@"prefix/drive_c/windows/system32/engine.dll", [NSData data]);
        Write(@"prefix/drive_c/windows/winsxs/amd64_example_1/deep.dll", [NSData data]);
        Write(@"prefix/drive_c/windows/winsxs/x86_example_1/late.dll", [NSData data]);
        NSArray *missing = [folder missingFilesWithWineFolder:At(@"wine") prefix:At(@"prefix") searchFolders:nil error:NULL];
        PASS_EQUAL(Listed(missing), @"engine.dll:x86 late.dll:x86_64 only32.dll:x86_64 plugin-only.dll:x86_64",
                   "is not missing, if it is for the right architecture");
        [[NSFileManager defaultManager] removeFileAtPath:At(@"prefix/drive_c/windows/syswow64") handler:nil];
        missing = [folder missingFilesWithWineFolder:At(@"wine") prefix:At(@"prefix") searchFolders:nil error:NULL];
        PASS_EQUAL(Listed(missing), @"control.ocx:x86 late.dll:x86_64 only32.dll:x86_64 plugin-only.dll:x86_64 runtime.dll:x86_64",
                   "the system folder of a prefix for 32-bit programs alone counts for those");
        Write(@"prefix/drive_c/Sound/Control.OCX", PE(NO, YES, @"kernel32.dll", @""));
        Write(@"prefix/drive_c/Sound/runtime.dll", PE(NO, YES, @"kernel32.dll", @""));
        Write(@"prefix/drive_c/Sound/late.dll", PE(YES, YES, @"kernel32.dll", @""));
        missing = [folder missingFilesWithWineFolder:At(@"wine") prefix:At(@"prefix")
                                       searchFolders:[NSArray arrayWithObject:At(@"prefix/drive_c/Sound")] error:NULL];
        PASS_EQUAL(Listed(missing), @"only32.dll:x86_64 plugin-only.dll:x86_64 runtime.dll:x86_64",
                   "nor what lies in a search folder, again for the right architecture");
    END_SET("What the installer put into the system folders")

    START_SET("Folders that cannot be read")
        NSError *error = nil;
        PASS([BTProgramFolder folderWithPath:At(@"nowhere") error:&error] == nil
             && [error localizedDescription] != nil, "no program folder");
        BTProgramFolder *folder = [BTProgramFolder folderWithPath:At(@"app") error:NULL];
        error = nil;
        PASS([folder missingFilesWithWineFolder:At(@"nowhere") prefix:nil searchFolders:nil error:&error] == nil
             && error != nil, "no Wine: an error, not an empty list");
    END_SET("Folders that cannot be read")

    [[NSFileManager defaultManager] removeFileAtPath:base handler:nil];
    [base release];
    [pool release];
    return 0;
}
