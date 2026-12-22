/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTPartScript.h"

static BTPartVerb *Verb(BTPartScript *script, NSString *name)
{
    for (BTPartVerb *verb in [script verbs])
    {
        if ([[verb name] isEqualToString:name])
        {
            return verb;
        }
    }
    return nil;
}

static NSString *Names(BTPartScript *script, NSString *verb, BTArchitecture architecture)
{
    return [[[[Verb(script, verb) fileNamesForArchitecture:architecture] allObjects]
        sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

static NSString *Suppliers(BTPartScript *script, NSString *file, BTArchitecture architecture)
{
    NSMutableArray *names = [NSMutableArray array];
    for (BTPartVerb *verb in [script verbsForFile:file architecture:architecture])
    {
        [names addObject:[verb name]];
    }
    return [names componentsJoinedByString:@" "];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    const BTArchitecture x86 = BTArchitectureX86;
    const BTArchitecture x64 = BTArchitectureX86_64;

    START_SET("Entries and the libraries they install")
        NSError *error = nil;
        BTPartScript *script = [BTPartScript scriptWithPath:@"Fixtures/parts.sh" error:&error];
        PASS(script != nil, "the script is read");
        PASS_EQUAL([script version], @"20990101", "and its version");
        PASS([[script verbs] count] == 14, "only described libraries count, no programs, comments or here-documents");

        PASS_EQUAL(Names(script, @"basicrun", x86), @"basicvm.dll", "a compressed file gets its real extension");
        PASS_EQUAL(Names(script, @"basicrun", x64), @"", "and is there for 32 bit only");
        PASS_EQUAL(Names(script, @"controls", x86), @"common.ocx grid.ocx mask32.ocx",
                   "files a helper unpacks into the system folder, but not those it unpacks elsewhere");
        PASS_EQUAL(Names(script, @"script_ocx", x86), @"script.ocx", "compressed controls");
        PASS_EQUAL(Names(script, @"puff9_2", x86), @"puff9_2.dll", "a helper that builds the name from a number");
        PASS_EQUAL(Names(script, @"puff9_2", x64), @"puff9_2.dll", "for 64 bit too");
        PASS_EQUAL(Names(script, @"puff9", x86), @"puff9_1.dll puff9_2.dll",
                   "a pattern covers what the entry itself lists, and nothing beyond");
        PASS_EQUAL(Names(script, @"fw140", x86), @"fw140.dll fw140m.dll fw140u.dll",
                   "loops over names; no type libraries, subfolders or temporary copies");
        PASS_EQUAL(Names(script, @"fwpattern", x86), @"fw140.dll fw140m.dll fw140u.dll",
                   "without a list of its own a pattern covers the names others spell out");
        PASS_EQUAL(Names(script, @"cxxrun2015", x86), @"cxx140.dll fw140.dll fw140u.dll",
                   "an installer: the title and the native list, without what is set for 64 bit only");
        PASS_EQUAL(Names(script, @"cxxrun2015", x64), @"cxx140.dll cxx140_1.dll fw140.dll fw140u.dll",
                   "its 64-bit installer");
        PASS_EQUAL(Names(script, @"cxxrun2022", x86), @"cxx140.dll fw140.dll", "a title that lists names without extension");
        PASS_EQUAL(Names(script, @"cxxrun2022", x64), @"", "no 64-bit installer, no 64-bit files");
        PASS_EQUAL(Names(script, @"only64", x86), @"", "an entry for 64 bit only");
        PASS_EQUAL(Names(script, @"only64", x64), @"sound2_0.dll sound2_1.dll", "has 64-bit files");
        PASS_EQUAL(Names(script, @"bundle", x86), @"", "an entry that calls others installs nothing itself");
        PASS([Verb(script, @"bundle") isManualDownload] && ![Verb(script, @"basicrun") isManualDownload],
             "manual downloads are marked");
        PASS_EQUAL(Names(script, @"cleaner", x86), @"codec.dll media.dll",
                   "renamed files count once, removed and saved ones do not");
        PASS_EQUAL([Verb(script, @"basicrun") title], @"Example Basic runtime", "titles are kept");
    END_SET("Entries and the libraries they install")

    START_SET("Looking up a library")
        BTPartScript *script = [BTPartScript scriptWithPath:@"Fixtures/parts.sh" error:NULL];
        PASS_EQUAL(Suppliers(script, @"BasicVM.DLL", x86), @"basicrun", "whatever the case");
        PASS_EQUAL(Suppliers(script, @"fw140.dll", x86), @"cxxrun2015 cxxrun2022 fw140 fwpattern", "all entries");
        PASS_EQUAL(Suppliers(script, @"fw140.dll", x64), @"cxxrun2015", "those for 64 bit");
        PASS_EQUAL(Suppliers(script, @"database.dll", x86), @"", "an entry our prefixes cannot use is left out");
        PASS(![Verb(script, @"only32") isUsable], "and says so");
        PASS_EQUAL(Suppliers(script, @"stray.dll", x86), @"", "a setting alone installs nothing");
        PASS_EQUAL(Suppliers(script, @"nothing.dll", x86), @"", "text in a here-document is no entry");
        PASS([[script fileNamesForArchitecture:x86] containsObject:@"grid.ocx"]
             && ![[script fileNamesForArchitecture:x86] containsObject:@"api-ms-win-crt-heap-l1-1-0.dll"],
             "all names, without the api sets");
        PASS([[script fileNamesForArchitecture:BTArchitectureARM64] count] == 0, "nothing for ARM64");
    END_SET("Looking up a library")

    START_SET("Text that is no such script")
        NSError *error = nil;
        PASS([BTPartScript scriptWithString:@"#!/bin/sh\necho hello\n" error:&error] == nil
             && [error localizedDescription] != nil, "another script is refused");
        PASS([BTPartScript scriptWithPath:@"Fixtures/no-such-file" error:&error] == nil, "so is a missing file");
        NSString *loop = @"w_metadata a dlls \\\n    title=\"A\"\n\nload_a()\n{\n    helper_a\n}\n\n"
            @"helper_a()\n{\n    for i in 1 2 3 4 5 6 7 8 9; do\n        helper_a\n        helper_a\n    done\n}\n";
        PASS([BTPartScript scriptWithString:loop error:&error] != nil, "a function that calls itself ends");
        NSString *whole = [NSString stringWithContentsOfFile:@"Fixtures/parts.sh"
                                                    encoding:NSUTF8StringEncoding error:NULL];
        for (NSUInteger length = 0; length < [whole length]; length += 7)
        {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            [BTPartScript scriptWithString:[whole substringToIndex:length] error:NULL];
            [inner release];
        }
        PASS(YES, "a script that breaks off anywhere is survived");
    END_SET("Text that is no such script")

    [pool release];
    return 0;
}
