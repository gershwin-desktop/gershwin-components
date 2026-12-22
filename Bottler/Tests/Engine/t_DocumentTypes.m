/* t_DocumentTypes.m - which documents a program registered, found in the
   text of Wine's registry files, with the names and pictures it gave them.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTDocumentTypes.h"

static NSString *key(NSString *name, NSString *lines)
{
    return [NSString stringWithFormat:@"[Software\\\\Classes\\\\%@] 1\n#time=1\n%@\n\n",
            [name stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"], lines];
}

static BTDocumentType *typeFor(NSArray *types, NSString *extension)
{
    BTDocumentType *found = nil;
    for (BTDocumentType *type in types) {
        if ([[type extensions] containsObject:extension]) {
            PASS(found == nil, "%s belongs to one type only", [extension UTF8String]);
            found = type;
        }
    }
    return found;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *program = @"C:\\Program Files\\Reader\\Reader.exe";
    NSString *open = @"@=\"\\\"C:\\\\Program Files\\\\Reader\\\\reader.exe\\\" \\\"%1\\\"\"";
    NSString *machine = [@[
        key(@".gif", @"@=\"giffile\""),
        key(@"giffile\\shell\\open\\command", @"@=\"\\\"C:\\\\Browser.exe\\\" -nohome\""),
        key(@".epub", @"@=\"Reader.epub\""),
        key(@"Reader.epub", @"@=\"EPUB File\""),
        key(@"Reader.epub\\DefaultIcon", @"@=\"\\\"C:\\\\Program Files\\\\Reader\\\\Reader.exe\\\",2\""),
        key(@"Reader.epub\\shell\\open\\command", open),
        key(@".PDF\\OpenWithProgids", @"\"Reader.pdf\"=hex(0):"),
        key(@".pdfa\\OpenWithProgids", @"\"reader.PDF\"=\"\""),
        key(@"Reader.pdf\\DefaultIcon", @"@=\"C:\\\\Program Files\\\\Reader\\\\Reader.exe,0\""),
        key(@"Reader.pdf\\shell\\open\\command", open),
        key(@".exe\\OpenWithProgids", @"\"Reader.pdf\"=\"\""),
        key(@"Applications\\reader.exe\\shell\\open\\command", open),
        key(@"Applications\\reader.exe\\SupportedTypes", @"\".cbz\"=\"\"\n\".pdf\"=\"\"\n\"*\"=\"\"\n\".dll\"=\"\""),
        key(@"reader\\shell\\open\\command", open)
    ] componentsJoinedByString:@""];
    NSString *person = [key(@"Reader.epub", @"@=\"My book\"") stringByAppendingString:key(@".own", @"@=\"Reader.epub\"")];
    NSArray *types = [BTDocumentTypes typesForProgram:program registryTexts:@[machine, person]
                                    furtherExtensions:@[@"DJVU", @"epub", @"exe", @"a/b"]];

    BTDocumentType *epub = typeFor(types, @"epub");
    PASS([[epub name] isEqual:@"My book"] && [[epub extensions] isEqual:(@[@"epub", @"own"])],
         "a type with the person's own name and extension");
    PASS([[epub iconPath] isEqual:program] && [epub iconIndex] == 2, "and the picture made for it");
    BTDocumentType *pdf = typeFor(types, @"pdf");
    PASS([[pdf extensions] isEqual:(@[@"pdf", @"pdfa"])], "types the program is only offered for count too");
    PASS([[pdf name] isEqual:@"pdf"], "a type without a name is called by its extension");
    PASS([pdf iconPath] == nil, "the program's own picture is no document picture");
    PASS(typeFor(types, @"cbz") != nil && typeFor(types, @"djvu") != nil,
         "supported types and those known from elsewhere are added");
    PASS(typeFor(types, @"gif") == nil, "types of other programs are left out");
    PASS(typeFor(types, @"exe") == nil && typeFor(types, @"dll") == nil && [types count] == 4,
         "programs and patterns are no documents");

    NSDictionary *info = [epub infoWithIconName:@"epub.png"];
    PASS([[info objectForKey:@"CFBundleTypeIconFile"] isEqual:@"epub.png"]
         && [[info objectForKey:@"CFBundleTypeRole"] isEqual:@"Viewer"]
         && [[info objectForKey:@"CFBundleTypeExtensions"] isEqual:[epub extensions]], "the entry for the application");
    PASS([[pdf infoWithIconName:nil] objectForKey:@"CFBundleTypeIconFile"] == nil,
         "without a picture the desktop draws one");
    PASS_EQUAL([BTDocumentTypes programOfCommandLine:@"C:\\My Files\\p.EXE /x \"%1\""], @"C:\\My Files\\p.EXE",
               "a command line without quotes");
    PASS([BTDocumentTypes programOfCommandLine:@"\""] != nil && [BTDocumentTypes programOfCommandLine:@""] != nil,
         "a damaged command line does no harm");
    PASS([[BTDocumentTypes typesForProgram:program registryTexts:@[@""] furtherExtensions:nil] count] == 0,
         "an empty registry has no types");
    [pool release];
    return 0;
}
