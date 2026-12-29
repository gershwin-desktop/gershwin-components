/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTManifest.h"
#import "BTYAMLReader.h"

static NSData *Bytes(NSString *text)
{
    return [text dataUsingEncoding:NSUTF8StringEncoding];
}

static id Value(NSString *text, NSString *key)
{
    return [[BTYAMLReader mapWithData:Bytes(text) error:NULL] objectForKey:key];
}

static NSUInteger ErrorLine(NSString *text)
{
    NSError *error = nil;
    if ([BTYAMLReader mapWithData:Bytes(text) error:&error] != nil)
    {
        return 0;
    }
    return [[[error userInfo] objectForKey:BTYAMLErrorLineKey] unsignedIntegerValue];
}

static BTManifest *Real(NSString *identifier)
{
    NSError *error = nil;
    BTManifest *manifest = [BTManifest manifestWithFolder:
        [@"Fixtures/manifests" stringByAppendingPathComponent:identifier] error:&error];
    if (manifest == nil)
    {
        NSLog(@"%@: %@", identifier, [error localizedDescription]);
    }
    return manifest;
}

static NSString *Choice(NSString *identifier)
{
    BTInstaller *best = [Real(identifier) bestInstallerForLanguage:nil];
    return best == nil ? @"none" : [NSString stringWithFormat:@"%@ %@ %@ %@", [best architecture], [best type],
        [best nestedType] != nil ? [best nestedType] : @"-", [best scope] != nil ? [best scope] : @"-"];
}

static NSString * const kHash = @"0123456789ABCDEF0123456789abcdef0123456789abcdef0123456789abcdef";

/* The words of an icon as a manifest lists them; its address is /N.png. */
static NSString *Icon(int number, NSString *words)
{
    return [NSString stringWithFormat:@"- IconUrl: https://icons.example.org/%d.png\n  IconSha256: %@\n%@",
        number, kHash, words];
}

static NSString *IconOf(NSArray *icons)
{
    NSString *text = [NSString stringWithFormat:@"PackageIdentifier: Some.Program\nPackageVersion: '1'\n"
        @"PackageLocale: en-US\nIcons:\n%@Installers:\n- Architecture: x64\n  InstallerType: exe\n"
        @"  InstallerUrl: https://example.org/a.exe\n  InstallerSha256: %@\n"
        @"ManifestType: merged\nManifestVersion: 1.12.0\n", [icons componentsJoinedByString:@""], kHash];
    BTManifest *manifest = [BTManifest manifestWithData:Bytes(text) error:NULL];
    return manifest == nil ? @"no manifest" : [[manifest iconURLStringWithSHA256:NULL] lastPathComponent];
}

/* A merged manifest: what is said for all installers, and each installer. */
static NSString *Made(NSString *root, NSArray *installers)
{
    NSMutableString *text = [NSMutableString stringWithString:
        @"PackageIdentifier: Some.Program\nPackageVersion: '1.10'\nPackageLocale: en-US\nPackageName: Program\n"
        @"ManifestType: merged\nManifestVersion: 1.12.0\n"];
    [text appendString:root];
    [text appendString:@"Installers:\n"];
    for (NSString *installer in installers)
    {
        [text appendFormat:@"- InstallerUrl: https://example.com/a.exe\n  InstallerSha256: %@\n  %@\n", kHash,
              [[installer componentsSeparatedByString:@"\n"] componentsJoinedByString:@"\n  "]];
    }
    return text;
}

static BTInstaller *Best(NSString *root, NSArray *installers, NSString *language)
{
    NSError *error = nil;
    BTManifest *manifest = [BTManifest manifestWithData:Bytes(Made(root, installers)) error:&error];
    if (manifest == nil)
    {
        NSLog(@"%@", [error localizedDescription]);
    }
    return [manifest bestInstallerForLanguage:language];
}

static NSUInteger BadLine(NSString *text)
{
    NSError *error = nil;
    if ([BTManifest manifestWithData:Bytes(text) error:&error] != nil)
    {
        return 0;
    }
    return [[[error userInfo] objectForKey:BTYAMLErrorLineKey] unsignedIntegerValue];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("The notation")
        PASS_EQUAL(Value(@"\uFEFFa: one two\r\nb: x\r\n", @"a"), @"one two", "byte order mark and CR LF");
        PASS_EQUAL(Value(@"# first\n\na: b # said\n", @"a"), @"b", "comments");
        PASS_EQUAL(Value(@"a: b#c\n", @"a"), @"b#c", "a number sign inside a word");
        PASS_EQUAL(Value(@"a: https://example.com/x?y=1\n", @"a"), @"https://example.com/x?y=1", "an address");
        PASS_EQUAL(Value(@"a: 'it''s: # so'  # end\n", @"a"), @"it's: # so", "single quotes");
        PASS_EQUAL(Value(@"a: \"q\\\"\\\\ \\u00e9\\x41\\n\"\n", @"a"), @"q\"\\ \u00e9A\n", "double quotes and escapes");
        PASS_EQUAL(Value(@"a: \"\\U0001F600\"\n", @"a"), @"\U0001F600", "an escape beyond 16 bits");
        PASS_EQUAL(Value(@"a: one\n  two\n\n  three\nb: x\n", @"a"), @"one two\nthree", "plain text over several lines");
        PASS_EQUAL(Value(@"a: 'one\n  two\n\n  three'\n", @"a"), @"one two\nthree", "quoted text over several lines");
        PASS_EQUAL(Value(@"a: \"one\\\n  two\"\n", @"a"), @"onetwo", "a line end that is taken back");
        PASS_EQUAL(Value(@"a: |\n  x\n    y\n\n  # z\n\nb: 1\n", @"a"), @"x\n  y\n\n# z\n", "literal text");
        PASS_EQUAL(Value(@"a: |-\n  x\n  y\n\n", @"a"), @"x\ny", "without the last line end");
        PASS_EQUAL(Value(@"a: |+\n  x\n\nb: 1\n", @"a"), @"x\n\n", "with all of them");
        PASS_EQUAL(Value(@"a: |2-\n    x\n  y\n", @"a"), @"  x\ny", "with a given indentation");
        PASS_EQUAL(Value(@"a: >-\n  x\n  y\n\n  z\n    in\n  out\n", @"a"), @"x y\nz\n  in\nout", "folded text");
        NSArray *both = [NSArray arrayWithObjects:@"x", @"y", nil];
        PASS_EQUAL(Value(@"a:\n- x\n- y\nb: 1\n", @"a"), both, "a list below its key");
        PASS_EQUAL(Value(@"a:\n  - x\n  - y\n", @"a"), both, "an indented list");
        PASS_EQUAL(Value(@"a: []\n", @"a"), [NSArray array], "an empty list");
        BTYAMLMap *map = [Value(@"a:\n- b: 1\n  c:\n    d: 2\n- b: 3\n", @"a") objectAtIndex:0];
        PASS_EQUAL([[map objectForKey:@"c"] objectForKey:@"d"], @"2", "maps in a list, and a map in a map");
        PASS([map lineForKey:@"c"] == 3, "keys know their line");
        PASS(Value(@"a:\nb: 1\n", @"a") == nil, "an empty value is none");
    END_SET("The notation")

    START_SET("What is not understood is refused, with its line")
        PASS(ErrorLine(@"a: 1\nb: &x 1\n") == 2, "anchors");
        PASS(ErrorLine(@"a: 1\nb: *x\n") == 2, "aliases");
        PASS(ErrorLine(@"a: !!str 1\n") == 1, "tags");
        PASS(ErrorLine(@"a: 1\nb: [x, y]\n") == 2, "filled flow lists");
        PASS(ErrorLine(@"a: {x: y}\n") == 1, "filled flow maps");
        PASS(ErrorLine(@"a: 1\na: 2\n") == 2, "a key given twice");
        PASS(ErrorLine(@"a: b: c\n") == 1, "a colon in plain text");
        PASS(ErrorLine(@"a: 1\n\nword\n") == 3, "a line without key");
        PASS(ErrorLine(@"a:\n    b: 1\n  c: 2\n") == 3, "an indentation between two levels");
        PASS(ErrorLine(@"a: 1\n\tb: 2\n") == 2, "a tab as indentation");
        PASS(ErrorLine(@"a: 1\nb: 'x\nc: 2\n") == 2, "a missing closing quote");
        PASS(ErrorLine(@"a: 'x' y\n") == 1, "text after the closing quote");
        PASS(ErrorLine(@"a: \"\\q\"\n") == 1, "an unknown escape");
        PASS(ErrorLine(@"a: |x\n  y\n") == 1, "an unknown block form");
        PASS(ErrorLine(@"a: 1\n---\nb: 2\n") == 2, "a second document");
        PASS(ErrorLine(@"- a\n") == 1, "a list at the top");
        PASS(ErrorLine(@"") == 1, "nothing at all");
        const unsigned char latin[] = { 'a', ':', ' ', 0xe9, '\n' };
        PASS([BTYAMLReader mapWithData:[NSData dataWithBytes:latin length:sizeof(latin)] error:NULL] == nil,
             "text that is not UTF-8");
        NSMutableString *deep = [NSMutableString string];
        for (int i = 0; i < 5000; i++)
        {
            [deep appendString:@"- "];
        }
        PASS(ErrorLine([NSString stringWithFormat:@"a:\n%@x\n", deep]) == 2, "endless nesting");
    END_SET("What is not understood is refused, with its line")

    START_SET("Real manifests")
        BTManifest *seven = Real(@"7zip.7zip");
        PASS_EQUAL([seven identifier], @"7zip.7zip", "id");
        PASS_EQUAL([seven version], @"26.06", "a version is text, not a number");
        PASS_EQUAL([seven name], @"7-Zip", "name");
        PASS([[[seven bestInstallerForLanguage:nil] releaseDate] length] == 10, "release date");
        PASS_EQUAL([seven publisher], @"Igor Pavlov", "publisher");
        PASS([[seven shortDescription] length] > 0 && [[seven license] length] > 0
             && [[seven homepage] hasPrefix:@"https://"], "description, license and home page");
        BTInstaller *best = [seven bestInstallerForLanguage:nil];
        PASS_EQUAL([[best URL] absoluteString],
                   @"https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe", "the 64-bit installer");
        PASS_EQUAL([best silentArguments], @"/S", "the manifest's switch for a type without usual ones");
        PASS([[best sha256] length] == 64, "and its checksum");

        PASS_EQUAL(Choice(@"Notepad++.Notepad++"), @"x64 nullsoft - machine", "the first of equal ones");
        PASS_EQUAL(Choice(@"PuTTY.PuTTY"), @"x64 wix - machine", "wix");
        PASS_EQUAL(Choice(@"Git.Git"), @"x64 inno - machine", "for all users, though the other comes first");
        PASS_EQUAL(Choice(@"HandBrake.HandBrake"), @"x64 nullsoft - machine", "type and scope from the root");
        PASS_EQUAL(Choice(@"Microsoft.VCRedist.2015+.x86"), @"x86 burn - machine", "burn, 32 bit only");
        PASS_EQUAL(Choice(@"Rufus.Rufus"), @"x64 portable - -", "a program without installer");
        PASS_EQUAL(Choice(@"Geeks3D.FurMark.2"), @"x64 inno - machine", "an installer before an archive without scope");
        PASS_EQUAL(Choice(@"Microsoft.VisualStudioCode"), @"x64 inno - machine", "user and machine installers");
        PASS_EQUAL(Choice(@"WinMerge.WinMerge"), @"x64 inno - machine", "the same");
        PASS_EQUAL(Choice(@"Microsoft.WindowsTerminal"), @"none", "msix only");
        PASS_EQUAL(Choice(@"IrfanSkiljan.IrfanView"), @"x64 exe - machine", "exe");
        PASS_EQUAL(Choice(@"TheDocumentFoundation.LibreOffice"), @"x64 msi - machine", "msi");
        PASS_EQUAL(Choice(@"dotPDN.PaintDotNet"), @"x64 zip exe machine", "an installer in an archive");

        PASS_EQUAL([[Real(@"7zip.7zip") bestInstallerForLanguage:nil preferring32Bit:YES] architecture], @"x86",
                   "a runtime for 32-bit programs");
        BTInstaller *paint = [Real(@"dotPDN.PaintDotNet") bestInstallerForLanguage:nil];
        PASS([[paint nestedPaths] count] == 1 && [[[paint nestedPaths] objectAtIndex:0] hasSuffix:@".exe"],
             "the path inside the archive");
        PASS_EQUAL([paint silentArguments], @"/auto", "with its own switches");
        PASS_EQUAL([paint productCode], @"{B4E18504-BFEE-461C-AA97-5DD40848C0AD}", "and product code");

        BTInstaller *python = [Real(@"Python.Python.3.13") bestInstallerForLanguage:nil];
        PASS_EQUAL([python silentArguments], @"/quiet /norestart InstallAllUsers=1 PrependPath=1",
                   "the usual silent switch and the manifest's own addition");
        PASS_EQUAL([[python switches] objectForKey:@"InstallLocation"], @"DefaultAllUsersTargetDir=<INSTALLPATH>",
                   "the manifest's switch replaces the usual one");
        PASS_EQUAL([[Real(@"DominikReichl.KeePass") bestInstallerForLanguage:nil] silentArguments],
                   @"/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ALLUSERS", "the same with inno");
        PASS_EQUAL([[Real(@"HandBrake.HandBrake") bestInstallerForLanguage:nil] packageDependencies],
                   [NSArray arrayWithObject:@"Microsoft.DotNet.DesktopRuntime.10"], "dependencies from the root");

        NSError *error = nil;
        BTManifest *merged = [BTManifest manifestWithData:
            [NSData dataWithContentsOfFile:@"Fixtures/merged/HandBrake.HandBrake.yaml"] error:&error];
        BTManifest *split = Real(@"HandBrake.HandBrake");
        PASS(merged != nil, "the one-file form is read");
        PASS_EQUAL([merged version], [split version], "same version");
        PASS_EQUAL([merged name], [split name], "same name");
        PASS_EQUAL([merged shortDescription], [split shortDescription], "same description");
        PASS_EQUAL([merged textForKey:@"Description" language:nil], [split textForKey:@"Description" language:nil],
                   "same long text, though written differently");
        PASS_EQUAL([[merged bestInstallerForLanguage:nil] sha256], [[split bestInstallerForLanguage:nil] sha256],
                   "same installer");
        PASS_EQUAL([[merged bestInstallerForLanguage:nil] packageDependencies],
                   [[split bestInstallerForLanguage:nil] packageDependencies], "same dependencies");
    END_SET("Real manifests")

    START_SET("Choosing and inheriting")
        NSString *inno = @"InstallerType: inno\n";
        NSArray *languages = [NSArray arrayWithObjects:@"Architecture: x64\nInstallerLocale: fr-FR",
            @"Architecture: x64", @"Architecture: x64\nInstallerLocale: en-US",
            @"Architecture: x64\nInstallerLocale: de-DE", nil];
        PASS_EQUAL([Best(inno, languages, @"de-DE") locale], @"de-DE", "the user's language");
        PASS_EQUAL([Best(inno, languages, @"de") locale], @"de-DE", "without its region");
        PASS_EQUAL([Best(inno, languages, @"it-IT") locale], @"en-US", "else English");
        PASS([Best(inno, [languages subarrayWithRange:NSMakeRange(0, 2)], @"it") locale] == nil, "else none named");
        NSArray *mixed = [NSArray arrayWithObjects:@"Architecture: arm64\nScope: machine", @"Architecture: neutral",
            @"Architecture: x86\nScope: user", @"Architecture: x64\nInstallerType: msix", nil];
        PASS_EQUAL([Best(inno, mixed, nil) architecture], @"x86", "32 bit before neutral, never ARM or msix");
        PASS([Best(inno, [mixed subarrayWithRange:NSMakeRange(0, 1)], nil) architecture] == nil, "ARM alone is none");
        PASS(Best(@"InstallerType: inno\nUnsupportedOSArchitectures:\n- x64\n",
                  [NSArray arrayWithObject:@"Architecture: x86"], nil) == nil, "what refuses 64-bit Windows is none");

        BTInstaller *made = Best(@"InstallerType: exe\nInstallerSwitches:\n  Silent: /q\n  Custom: /a\nDependencies:\n"
            @"  PackageDependencies:\n  - PackageIdentifier: A.B\nInstallerSuccessCodes:\n- 3010\n",
            [NSArray arrayWithObject:@"Architecture: x64\nInstallerSwitches:\n  Custom: /b\nDependencies:\n"
             @"  PackageDependencies:\n  - PackageIdentifier: C.D\n    MinimumVersion: 1.0"], nil);
        PASS_EQUAL([made silentArguments], @"/q /b", "single switches are replaced, the others stay");
        PASS_EQUAL([made packageDependencies], [NSArray arrayWithObject:@"C.D"], "dependencies are replaced as a whole");
        PASS_EQUAL([made successCodes], [NSArray arrayWithObject:[NSNumber numberWithInt:3010]], "exit codes");
        PASS_EQUAL([made silentArgumentsForFolder:@"C:\\Pad"], @"/q /b", "most installers know their folder");
        BTInstaller *told = Best(@"InstallerType: exe\nInstallerSwitches:\n  Silent: install --confirm-command\n",
                                 [NSArray arrayWithObject:@"Architecture: x64"], nil);
        PASS_EQUAL([told silentArgumentsForFolder:@"C:\\My Pad"], @"install --confirm-command --root \"C:\\My Pad\"",
                   "one made with Qt's framework is told");
        PASS([Best(@"InstallerType: exe\n", [NSArray arrayWithObject:@"Architecture: x64"], nil) silentArguments] == nil,
             "no silent switch is invented");
        PASS_EQUAL([[Best(@"InstallerType: zip\nNestedInstallerType: msi\nNestedInstallerFiles:\n"
                          @"- RelativeFilePath: .\\a\\b.msi\n", [NSArray arrayWithObject:@"Architecture: x64"], nil)
                       nestedPaths] objectAtIndex:0], @"a/b.msi", "backslashes become slashes");

        NSString *text = [Made(inno, [NSArray arrayWithObject:@"Architecture: x64"]) stringByAppendingString:
            @"ShortDescription: Hello\nLocalization:\n- PackageLocale: de-DE\n  ShortDescription: Hallo\n"];
        BTManifest *manifest = [BTManifest manifestWithData:Bytes(text) error:NULL];
        PASS_EQUAL([manifest textForKey:@"ShortDescription" language:@"de"], @"Hallo", "a translated text");
        PASS_EQUAL([manifest textForKey:@"PackageName" language:@"de"], @"Program", "one that is not translated");
        PASS_EQUAL([manifest shortDescription], @"Hello", "the default");
    END_SET("Choosing and inheriting")

    START_SET("Icons")
        BTManifest *real = [BTManifest manifestWithData:
            [NSData dataWithContentsOfFile:@"Fixtures/merged/HandBrake.HandBrake.yaml"] error:NULL];
        NSString *sum = nil;
        NSString *address = [real iconURLStringWithSHA256:&sum];
        PASS([sum hasPrefix:@"41b1001a"] && [address hasSuffix:[sum stringByAppendingString:@".ico"]],
             "the icon of a real manifest, with its checksum");
        PASS([Real(@"7zip.7zip") iconURLStringWithSHA256:&sum] == nil, "a manifest without an icon");

        NSString *small = Icon(1, @"  IconFileType: png\n  IconTheme: default\n  IconResolution: 32x32\n");
        NSString *large = Icon(2, @"  IconFileType: png\n  IconTheme: default\n  IconResolution: 256x256\n");
        NSString *dark = Icon(3, @"  IconFileType: ico\n  IconTheme: dark\n  IconResolution: custom\n");
        NSString *light = Icon(4, @"  IconFileType: ico\n  IconTheme: light\n");
        NSString *plain = Icon(5, @"  IconFileType: png\n");
        PASS_EQUAL(IconOf(@[small, large, dark]), @"2.png", "the largest for every background");
        PASS_EQUAL(IconOf(@[dark, light]), @"4.png", "a bright one before a dark one");
        PASS_EQUAL(IconOf(@[dark, plain]), @"5.png", "no theme means every background");
        PASS_EQUAL(IconOf(@[dark]), @"3.png", "a dark one is better than none");
        PASS(IconOf(@[Icon(6, @"  IconFileType: jpeg\n")]) == nil, "a photo is no icon");
        PASS(IconOf(@[@"- IconUrl: http://example.org/a.png\n  IconFileType: png\n  IconSha256: ", kHash, @"\n"]) == nil,
             "nor is one from an open connection");
        PASS(IconOf(@[@"- IconUrl: https://example.org/a.png\n  IconFileType: png\n"]) == nil,
             "nor one without a checksum");
        PASS(IconOf(@[@"- IconFileType: png\n  IconSha256: ", kHash, @"\n"]) == nil, "nor one without an address");
    END_SET("Icons")

    START_SET("Manifests that are refused")
        NSArray *one = [NSArray arrayWithObject:@"Architecture: x64"];
        NSString *inno = @"InstallerType: inno\n";
        PASS(BadLine(Made(inno, one)) == 0, "the pattern itself is fine");
        PASS(BadLine(Made(@"InstallerType: inno\nSurprise: 1\n", one)) == 8, "an unknown key");
        PASS(BadLine(Made(inno, [NSArray arrayWithObject:@"Architecture: x64\nNew: 1"])) == 12,
             "an unknown key of an installer");
        PASS(BadLine(Made(@"InstallerType: magic\n", one)) == 7, "an unknown installer type");
        PASS(BadLine(Made(@"InstallerType: inno\nScope: all\n", one)) == 8, "an unknown scope");
        PASS(BadLine(Made(inno, [NSArray arrayWithObject:@"Architecture: ia64"])) == 11, "an unknown architecture");
        PASS(BadLine(Made(@"InstallerType: inno\nTags: one\n", one)) == 8, "text in place of a list");
        PASS(BadLine(Made(@"InstallerType: inno\nPackageUrl:\n- x\n", one)) == 8, "a list in place of text");
        PASS(BadLine([Made(inno, one) stringByReplacingOccurrencesOfString:kHash withString:@"12"]) == 10,
             "a damaged checksum");
        PASS(BadLine([Made(inno, one) stringByReplacingOccurrencesOfString:@"https://" withString:@"file://"]) == 9,
             "an address that is no web address");
        PASS(BadLine([Made(inno, one) stringByReplacingOccurrencesOfString:@"1.12.0" withString:@"2.0.0"]) == 6,
             "a newer format");
        PASS(BadLine(Made(@"InstallerType: zip\nNestedInstallerType: exe\nNestedInstallerFiles:\n"
                          @"- RelativeFilePath: ..\\x.exe\n", one)) == 9, "a path that leaves the archive");

        NSString *folder = @"Fixtures/manifests/Rufus.Rufus/Rufus.Rufus";
        NSData *installer = [NSData dataWithContentsOfFile:[folder stringByAppendingString:@".installer.yaml"]];
        NSData *locale = [NSData dataWithContentsOfFile:[folder stringByAppendingString:@".locale.en-US.yaml"]];
        NSData *foreign = [NSData dataWithContentsOfFile:
            @"Fixtures/manifests/Git.Git/Git.Git.locale.en-US.yaml"];
        NSDictionary *files = [NSDictionary dictionaryWithObjectsAndKeys:installer, @"i", locale, @"l", nil];
        PASS([BTManifest manifestWithFiles:files error:NULL] != nil, "the version file is not needed");
        PASS([BTManifest manifestWithFiles:[NSDictionary dictionaryWithObject:installer forKey:@"i"] error:NULL] == nil,
             "a missing description is an error");
        NSError *error = nil;
        files = [NSDictionary dictionaryWithObjectsAndKeys:installer, @"i.yaml", foreign, @"l.yaml", nil];
        PASS([BTManifest manifestWithFiles:files error:&error] == nil
             && [[error localizedDescription] hasPrefix:@"l.yaml: Line "], "files of two programs, naming the file");
        PASS([BTManifest manifestWithFolder:@"Fixtures/no-such-folder" error:&error] == nil && error != nil,
             "a missing folder");
    END_SET("Manifests that are refused")

    START_SET("Damaged files")
        NSData *whole = [NSData dataWithContentsOfFile:@"Fixtures/merged/HandBrake.HandBrake.yaml"];
        NSData *made = Bytes(@"a: 'x''y'\nb: \"q\\u0041\n  w\"\nc: |2-\n   x\n\n  y\n"
            @"d: >+\n  f\n   g\n\ne:\n- - 1\n  - k: 2\nf: []\n");
        srandom(1);
        NSUInteger readable = 0;
        for (int i = 0; i < 6000; i++)
        {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            NSMutableData *noisy = [[(i % 3 == 0 ? whole : made) mutableCopy] autorelease];
            const char marks[] = "'\"|>-: #\n\\[]{}\t&2+";
            for (int n = 0; n < 3; n++)
            {
                ((char *)[noisy mutableBytes])[random() % [noisy length]] = marks[random() % (sizeof(marks) - 1)];
            }
            [noisy setLength:[noisy length] - random() % 20];
            NSError *error = nil;
            BTYAMLMap *map = [BTYAMLReader mapWithData:noisy error:&error];
            readable += map != nil;
            [BTManifest manifestWithData:noisy error:NULL];
            [inner release];
        }
        PASS(readable > 100 && readable < 5900, "are read or refused, and do no harm");
    END_SET("Damaged files")

    START_SET("Where a manifest is kept")
        PASS_EQUAL([BTManifest repositoryPathForIdentifier:@"Python.Python.3.13" version:@"3.13.1"],
                   @"manifests/p/Python/Python/3/13/3.13.1/", "every dot of the id is a folder");
        PASS_EQUAL([[BTManifest repositoryURLForIdentifier:@"Microsoft.VCRedist.2015+.x86" version:@"14.0"
                                                    suffix:@".installer"] absoluteString],
                   @"https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/m/Microsoft/VCRedist/"
                   @"2015%2B/x86/14.0/Microsoft.VCRedist.2015%2B.x86.installer.yaml", "the address of a file");
        PASS([BTManifest repositoryPathForIdentifier:@"a..b" version:@"1"] == nil, "an empty part");
        PASS([BTManifest repositoryPathForIdentifier:@"a/b.c" version:@"1"] == nil, "a slash");
        PASS([BTManifest repositoryPathForIdentifier:@"a.b" version:@".."] == nil, "a way out");
    END_SET("Where a manifest is kept")

    [pool release];
    return 0;
}
