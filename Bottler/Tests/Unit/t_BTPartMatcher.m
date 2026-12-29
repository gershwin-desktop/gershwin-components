/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTPartMatcher.h"

static NSArray *Rules(NSString *text)
{
    return [text propertyList];
}

static BTPartMatcher *Matcher(NSString *rules)
{
    BTPartScript *script = [BTPartScript scriptWithPath:@"Fixtures/parts.sh" error:NULL];
    return [[[BTPartMatcher alloc] initWithScript:script rules:Rules(rules)] autorelease];
}

static BOOL Refuses(NSString *rules, NSString *because)
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_BTPartMatcher-%d.plist", [[NSProcessInfo processInfo] processIdentifier]]];
    [rules writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSError *error = nil;
    BTPartMatcher *matcher = [BTPartMatcher matcherWithScriptPath:@"Fixtures/parts.sh" rulesPath:path error:&error];
    [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
    return matcher == nil && [[error localizedDescription] rangeOfString:because].location != NSNotFound;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    const BTArchitecture x86 = BTArchitectureX86;
    const BTArchitecture x64 = BTArchitectureX86_64;

    START_SET("Without rules")
        BTPartMatcher *matcher = Matcher(@"()");
        BTPartMatch *match = [matcher matchForFile:@"BasicVM.dll" architecture:x86];
        PASS_EQUAL([match verb], @"basicrun", "one entry is taken");
        PASS_EQUAL([match title], @"Example Basic runtime", "with its title");
        PASS_EQUAL([match partIdentifier], @"winetricks:basicrun", "and an identifier");
        match = [matcher matchForFile:@"fw140.dll" architecture:x86];
        PASS_EQUAL([match verb], @"fw140", "of several the one named like the file");
        PASS([[match candidates] count] == 4, "all are listed");
        match = [matcher matchForFile:@"cxx140.dll" architecture:x86];
        PASS([match isAmbiguous] && ![match isDecided] && [match partIdentifier] == nil,
             "otherwise nothing is guessed");
        match = [matcher matchForFile:@"unknown.dll" architecture:x86];
        PASS(match != nil && ![match isDecided] && ![match isAmbiguous] && [[match candidates] count] == 0,
             "an unknown library has no part");
        match = [matcher matchForFile:@"basicvm.dll" architecture:x64];
        PASS(![match isDecided], "nor has one that exists only for the other architecture");
    END_SET("Without rules")

    START_SET("With rules")
        BTPartMatcher *matcher = Matcher(
            @"( { Family = \"C++\"; Title = \"C++ runtime\"; Files = (\"fw140*.dll\", \"cxx140*.dll\");"
            @"    Entries = (\"cxxrun20*\", \"fw140\"); Winget = { \"x86_64\" = \"Example.Cxx.x64\"; }; },"
            @"  { Family = \"Basic\"; Title = \"Basic runtime\"; Entries = (\"basicrun\"); Megabytes = 317; },"
            @"  { Family = \"Second\"; Title = \"Never reached\"; Files = (\"fw140.dll\"); Entries = (\"fwpattern\"); } )");
        BTPartMatch *match = [matcher matchForFile:@"cxx140.dll" architecture:x86];
        PASS_EQUAL([match verb], @"cxxrun2022", "the newest of a family");
        PASS_EQUAL([match title], @"C++ runtime", "with the plain name");
        PASS_EQUAL([match family], @"C++", "and the rule that decided");
        match = [matcher matchForFile:@"fw140m.dll" architecture:x86];
        PASS_EQUAL([match verb], @"fw140", "the next pattern when the first has no candidate");
        match = [matcher matchForFile:@"fw140.dll" architecture:x86];
        PASS_EQUAL([match family], @"C++", "the first rule that covers a file decides");
        match = [matcher matchForFile:@"cxx140.dll" architecture:x64];
        PASS_EQUAL([match partIdentifier], @"winget:Example.Cxx.x64", "a winget package is preferred");
        PASS_EQUAL([match verb], @"cxxrun2015", "the entry is still known");
        match = [matcher matchForFile:@"cxx140_9.dll" architecture:x64];
        PASS_EQUAL([match partIdentifier], @"winget:Example.Cxx.x64",
                   "also for a file of the family that no entry names");
        match = [matcher matchForFile:@"cxx140_9.dll" architecture:x86];
        PASS(![match isDecided], "but not without a package for the architecture");
        match = [matcher matchForFile:@"basicvm.dll" architecture:x86];
        PASS_EQUAL([match title], @"Basic runtime", "a rule may cover all files of an entry");
        PASS_EQUAL([match titleWithSize], @"Basic runtime (317 MB)", "a large download is named");
        match = [BTPartMatch matchWithTitle:@"Small" winget:@"Example.Small" architecture:x64];
        [match setDownloadSize:3000000];
        PASS([[match titleWithSize] isEqual:@"Small"] && [match isDecided], "a small one is not");
        matcher = Matcher(@"( { Family = \"Basic\"; Title = \"Basic runtime\"; Entries = (\"basicrun\");"
            @"    Download = { URL = \"https://example.org/basic.exe\"; SHA256 = \"ab\"; Size = 12000000;"
            @"        Files = (\"basicvm.dll\", \"basicnew.dll\"); }; } )");
        match = [matcher matchForFile:@"BasicVM.dll" architecture:x86];
        PASS([[[match download] objectForKey:@"SHA256"] isEqual:@"ab"] && [match verb] == nil && [match isDecided],
             "a download of the rule is preferred to an entry");
        PASS_EQUAL([match titleWithSize], @"Basic runtime (12 MB)", "with its size");
        PASS_EQUAL([match partIdentifier], [[matcher matchForFile:@"basicnew.dll" architecture:x86] partIdentifier],
                   "the same part for all its files, also one that no entry names");
        PASS(![[matcher matchForFile:@"basicvm.dll" architecture:x64] isDecided], "it has 32-bit libraries only");
    END_SET("With rules")

    START_SET("The rules Bottler ships")
        NSError *error = nil;
        BTPartMatcher *matcher = [BTPartMatcher matcherWithScriptPath:@"Fixtures/parts.sh"
                                                            rulesPath:@"../../Resources/PartRules.plist"
                                                                error:&error];
        PASS(matcher != nil, "can be read");
        NSMutableSet *families = [NSMutableSet set];
        for (NSDictionary *rule in [matcher rules])
        {
            [families addObject:[rule objectForKey:@"Family"]];
        }
        PASS([families count] == [[matcher rules] count] && [families count] > 15, "each family once");
        PASS_EQUAL([[matcher matchForFile:@"vcruntime140_1.dll" architecture:x64] wingetIdentifier],
                   @"Microsoft.VCRedist.2015+.x64", "the Visual C++ runtime comes from winget");
        PASS_EQUAL([[matcher matchForFile:@"mfc140deu.dll" architecture:x86] wingetIdentifier],
                   @"Microsoft.VCRedist.2015+.x86", "with its translations");
        PASS(![[matcher matchForFile:@"vcruntime140d.dll" architecture:x64] isDecided]
             && ![[matcher matchForFile:@"mfc140ud.dll" architecture:x64] isDecided],
             "but not the debug libraries, which it does not contain");
        PASS_EQUAL([[matcher matchForFile:@"msvcr80.dll" architecture:x86] wingetIdentifier],
                   @"Microsoft.VCRedist.2005.x86", "older ones by their year");
        PASS([[matcher matchForFile:@"MSVBVM60.DLL" architecture:x86] download] != nil, "Visual Basic 6 comes from its maker");
        BTPartMatch *control = [matcher matchForFile:@"MSCOMCTL.OCX" architecture:x86];
        PASS([[[control download] objectForKey:@"Register"] boolValue]
             && [[control partIdentifier] isEqual:[[matcher matchForFile:@"mswinsck.ocx" architecture:x86] partIdentifier]],
             "and so do its controls, all in one part");
    END_SET("The rules Bottler ships")

    START_SET("Rules with mistakes")
        PASS(Refuses(@"( { Family = A; Title = B; Entry = (x); } )", @"unknown key Entry"), "an unknown key");
        PASS(Refuses(@"( { Family = A; Entries = (x); } )", @"Title"), "no title");
        PASS(Refuses(@"( { Family = A; Title = B; } )", @"neither"), "nothing it covers");
        PASS(Refuses(@"( { Family = A; Title = B; Files = (x); } )", @"nothing to install"), "nothing to install");
        PASS(Refuses(@"( { Family = A; Title = B; Files = x; Entries = (y); } )", @"wrong type"), "a wrong type");
        PASS(Refuses(@"( { Family = A; Title = B; Entries = (y); }, x )", @"Rule 2"), "the number of the rule is named");
        PASS(Refuses(@"( { Family = A; Title = B; Download = { URL = u; Size = 1; Files = (x); }; } )", @"wrong type"),
             "a download without a checksum");
        PASS(Refuses(@"nonsense {", @"cannot be read"), "no property list");
    END_SET("Rules with mistakes")

    [pool release];
    return 0;
}
