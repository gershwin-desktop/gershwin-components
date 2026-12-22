/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Files in a folder of the test's own.
 */

#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static inline NSString *newTestFolder(void)
{
    char template[] = "/tmp/bottler-test-XXXXXX";
    char *made = mkdtemp(template);
    NSCAssert(made != NULL, @"no temporary folder");
    return [NSString stringWithUTF8String:made];
}

static inline NSString *readFile(NSString *path)
{
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

static inline NSString *putFile(NSString *folder, NSString *name, NSString *text)
{
    NSString *path = [folder stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    return path;
}

static inline NSString *linkAt(NSString *path)
{
    return [[NSFileManager defaultManager] pathContentOfSymbolicLinkAtPath:path];
}

/* A Wine of a few small files, and a Windows folder made from it. */
static inline void putWine(NSString *wine)
{
    putFile(wine, @"bin/wine", @"program");
    putFile(wine, @"lib/wine/x86_64-windows/ntdll.dll", @"ntdll for 64 bit");
    putFile(wine, @"lib/wine/i386-windows/ntdll.dll", @"ntdll for 32 bit");
    putFile(wine, @"lib/wine/x86_64-windows/gdi32.dll", @"gdi32 for 64 bit");
    putFile(wine, @"share/wine/nls/empty.nls", @"");
    putFile(wine, @"share/wine/mono/m.dll", @"mono");
    putFile(wine, @"share/wine/fonts/f.fon", @"font");
    putFile(wine, @"share/wine/winmd/w.winmd", @"winmd");
}

static inline void putPrefix(NSString *prefix)
{
    putFile(prefix, @"drive_c/windows/system32/ntdll.dll", @"ntdll for 64 bit");
    putFile(prefix, @"drive_c/windows/syswow64/NTDLL.dll", @"ntdll for 32 bit");
    putFile(prefix, @"drive_c/windows/system32/gdi32.dll", @"gdi32 from a set");
    putFile(prefix, @"drive_c/windows/system32/empty.nls", @"");
    putFile(prefix, @"drive_c/Program Files/P/p.exe", @"the program itself");
    putFile(prefix, @"system.reg", @"registry");
}
