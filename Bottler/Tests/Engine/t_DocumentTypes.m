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
        key(@".epub", @"@=\"Reader.epub\"\n\"Content Type\"=\"application/epub+zip\""),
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
        key(@"reader\\shell\\open\\command", open),
        /* One literal in two lines, not two entries. */
        (@"[Software\\\\Reader\\\\Capabilities\\\\FileAssociations] 1\n\".DjVu\"=\"Reader.EPUB\"\n\".exe\"=\"Reader.epub\"\n"
        "\".alien\"=\"Other.file\"\n\n")
    ] componentsJoinedByString:@""];
    NSString *person = [key(@"Reader.epub", @"@=\"My book\"") stringByAppendingString:key(@".own", @"@=\"Reader.epub\"")];
    NSArray *types = [BTDocumentTypes typesForProgram:program registryTexts:@[machine, person]];

    BTDocumentType *epub = typeFor(types, @"epub");
    PASS([[epub name] isEqual:@"My book"] && [[epub extensions] isEqual:(@[@"djvu", @"epub", @"own"])],
         "a type with the person's own name and extension, and one the program offers");
    PASS(typeFor(types, @"alien") == nil, "what is offered for another program does not count");
    PASS([[epub iconPath] isEqual:program] && [epub iconIndex] == 2, "and the picture made for it");
    BTDocumentType *pdf = typeFor(types, @"pdf");
    PASS([[pdf extensions] isEqual:(@[@"pdf", @"pdfa"])], "types the program is only offered for count too");
    PASS([[pdf name] isEqual:@"pdf"], "a type without a name is called by its extension");
    PASS([pdf iconPath] == nil, "the program's own picture is no document picture");
    PASS(typeFor(types, @"cbz") != nil, "types the program only says it supports are added");
    PASS(typeFor(types, @"gif") == nil, "types of other programs are left out");
    PASS(typeFor(types, @"exe") == nil && typeFor(types, @"dll") == nil && [types count] == 3,
         "programs and patterns are no documents");

    NSDictionary *info = [epub infoWithIconName:@"epub.png"];
    PASS([[info objectForKey:@"NSIcon"] isEqual:@"epub.png"]
         && [[info objectForKey:@"NSRole"] isEqual:@"Viewer"]
         && [[info objectForKey:@"NSUnixExtensions"] isEqual:[epub extensions]]
         && [[info objectForKey:@"NSMIMETypes"] isEqual:@[@"application/epub+zip"]], "the entry for the application");
    PASS([[pdf infoWithIconName:nil] objectForKey:@"NSIcon"] == nil,
         "without a picture the desktop draws one");
    PASS_EQUAL([BTDocumentTypes programOfCommandLine:@"C:\\My Files\\p.EXE /x \"%1\""], @"C:\\My Files\\p.EXE",
               "a command line without quotes");
    PASS([BTDocumentTypes programOfCommandLine:@"\""] != nil && [BTDocumentTypes programOfCommandLine:@""] != nil,
         "a damaged command line does no harm");
    PASS([[BTDocumentTypes typesForProgram:program registryTexts:@[@""]] count] == 0,
         "an empty registry has no types");
    NSArray *commands = @[@[@"\"C:\\v.exe\" --started \"%1\"", @[@"--started", @"%1"]],
                          @[@"C:\\My v.exe -osint -url \"%l\"", @[@"-osint", @"-url", @"%1"]],
                          @[@"\"C:\\v.exe\" \"%1\" \"%2\" %*", @[]], @[@"\"C:\\v.exe\" -nohome", @[]],
                          @[@"C:\\v.exe", @[]], @[@"", @[]]];
    for (NSArray *command in commands) {
        PASS_EQUAL([BTDocumentTypes openArgumentsOfCommandLine:[command objectAtIndex:0]] ?: @[],
                   [command objectAtIndex:1], "how a document is opened");
    }
    [pool release];
    return 0;
}
