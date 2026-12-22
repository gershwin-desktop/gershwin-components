/* t_WineLinks.m - replacing the copies of Wine's files in a Windows folder
   by links and back: only identical files become links, copying back leaves
   the shared Wine alone, links follow a Wine that moved.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTWineLinks.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = newTestFolder();
    NSString *wine = [root stringByAppendingPathComponent:@"Wine/1.0"];
    NSString *prefix = [root stringByAppendingPathComponent:@"With space/Windows"];
    NSString *system = [prefix stringByAppendingPathComponent:@"drive_c/windows/system32"];
    NSString *ntdll = [system stringByAppendingPathComponent:@"ntdll.dll"];
    NSString *home = [prefix stringByAppendingPathComponent:@"drive_c/users/me/Documents"];
    NSError *error = nil;

    putWine(wine);
    putPrefix(prefix);
    putFile(root, @"Documents/letter.txt", @"letter");
    [fm createDirectoryAtPath:[home stringByDeletingLastPathComponent]
  withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createSymbolicLinkAtPath:home pathContent:[root stringByAppendingPathComponent:@"Documents"]];

    PASS([BTWineLinks linkPrefix:prefix toWine:wine error:&error], "a prefix can be linked");
    PASS_EQUAL(linkAt(ntdll), [wine stringByAppendingPathComponent:@"lib/wine/x86_64-windows/ntdll.dll"],
               "an identical file becomes a link");
    PASS_EQUAL(linkAt([prefix stringByAppendingPathComponent:@"drive_c/windows/syswow64/NTDLL.dll"]),
               [wine stringByAppendingPathComponent:@"lib/wine/i386-windows/ntdll.dll"],
               "the case of the name does not matter, the contents do");
    PASS(linkAt([system stringByAppendingPathComponent:@"gdi32.dll"]) == nil,
         "a file of the same name and size with other contents stays");
    PASS(linkAt([system stringByAppendingPathComponent:@"empty.nls"]) != nil, "an empty file becomes a link");
    PASS(linkAt([prefix stringByAppendingPathComponent:@"drive_c/Program Files/P/p.exe"]) == nil,
         "the program's own file stays");

    PASS([BTWineLinks copyLinkedFilesInPrefix:prefix error:&error], "links can become copies again");
    PASS(linkAt(ntdll) == nil && [readFile(ntdll) isEqual:@"ntdll for 64 bit"], "the copy has the contents");
    putFile(prefix, @"drive_c/windows/system32/ntdll.dll", @"from an installer");
    PASS_EQUAL(readFile([wine stringByAppendingPathComponent:@"lib/wine/x86_64-windows/ntdll.dll"]),
               @"ntdll for 64 bit", "writing to the copy leaves the shared file alone");
    PASS(linkAt(home) != nil, "a link to the person's own folder stays a link");
    putFile(prefix, @"drive_c/windows/system32/ntdll.dll", @"ntdll for 64 bit");

    chmod([[wine stringByAppendingPathComponent:@"lib/wine/x86_64-windows/ntdll.dll"] UTF8String], 0444);
    [BTWineLinks linkPrefix:prefix toWine:wine error:NULL];
    [BTWineLinks copyLinkedFilesInPrefix:prefix error:NULL];
    PASS([fm isWritableFileAtPath:ntdll]
         && [[[fm attributesOfItemAtPath:ntdll error:NULL] objectForKey:NSFilePosixPermissions] intValue] == 0644,
         "the copy of a read-only file can be written");

    [BTWineLinks linkPrefix:prefix toWine:wine error:NULL];
    NSString *moved = [root stringByAppendingPathComponent:@"Elsewhere/Wine/1.0"];
    [fm createDirectoryAtPath:[moved stringByDeletingLastPathComponent]
  withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm moveItemAtPath:wine toPath:moved error:NULL];
    PASS([BTWineLinks pointPrefix:prefix atWine:moved error:&error]
         && [readFile(ntdll) isEqual:@"ntdll for 64 bit"], "links follow a Wine that moved");
    PASS_EQUAL(linkAt(home), [root stringByAppendingPathComponent:@"Documents"],
               "the person's own folder is not taken for a Wine folder");

    [fm removeItemAtPath:[moved stringByAppendingPathComponent:@"lib"] error:NULL];
    error = nil;
    PASS(![BTWineLinks copyLinkedFilesInPrefix:prefix error:&error] && error != nil,
         "a missing Wine file is an error");
    PASS(linkAt(ntdll) != nil, "and the link is left as it was");
    error = nil;
    PASS(![BTWineLinks linkPrefix:prefix toWine:@"/nonexistent" error:&error] && error != nil,
         "a missing Wine folder is an error");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
