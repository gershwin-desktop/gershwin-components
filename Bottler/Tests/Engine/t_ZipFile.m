/* t_ZipFile.m - unpacking zip files, which come from anywhere.  What the
   winget list needs of it, with damaged data at every byte, is tested by
   ../Unit/t_BTCatalog.m.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "BTTestZip.h"
#import "Testing.h"
#import "BTZipFile.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSString *root = newTestFolder();
    NSString *path = [root stringByAppendingPathComponent:@"a.zip"];
    NSString *target = [root stringByAppendingPathComponent:@"out"];

    [testZip(@[@"Tool/", @"", @"Tool/tool.exe", @"program", @"Tool\\data\\\u00fc.txt", @"text"], 0) writeToFile:path atomically:YES];
    PASS([BTZipFile isZipFileAtPath:path], "a zip file is known by its beginning");
    BTZipFile *zip = [BTZipFile zipFileWithPath:path error:&error];
    PASS_EQUAL([zip names], (@[@"Tool/tool.exe", @"Tool/data/\u00fc.txt"]), "files, with one kind of separator");
    PASS([zip unpackedSize] == 11, "the size of all");
    PASS([zip extractToFolder:target error:&error], "it is unpacked");
    PASS_EQUAL(readFile([target stringByAppendingPathComponent:@"Tool/tool.exe"]), @"program", "a file");
    PASS_EQUAL(readFile([target stringByAppendingPathComponent:@"Tool/data/\u00fc.txt"]), @"text", "in a folder of its own");
    PASS(![zip extractToFolder:target error:&error] && [error code] == BTZipFileErrorCannotWrite,
         "never into a folder that exists");

    for (NSString *name in @[@"../x", @"/x", @"a/../../x", @"..\\x", @"C:\\x", @"c:", @"a//b", @"a\nb", @"."]) {
        [testZip(@[name, @"bad"], 0) writeToFile:path atomically:YES];
        PASS([BTZipFile zipFileWithPath:path error:&error] == nil && [error code] == BTZipFileErrorFormat,
             "refused: %s", [name UTF8String]);
    }
    [fm removeItemAtPath:target error:NULL];
    [testZip(@[@"a.txt", @"1", @"a.txt", @"2"], 0) writeToFile:path atomically:YES];
    PASS(![[BTZipFile zipFileWithPath:path error:&error] extractToFolder:target error:&error], "a name used twice");
    for (NSNumber *method in @[@9, @12, @14]) {
        [fm removeItemAtPath:target error:NULL];
        [testZip(@[@"a.txt", @"1"], [method intValue]) writeToFile:path atomically:YES];
        PASS(![[BTZipFile zipFileWithPath:path error:&error] extractToFolder:target error:&error]
             && [error code] == BTZipFileErrorFormat, "method %d is unknown", [method intValue]);
    }
    putFile(root, @"a.zip", @"no zip");
    PASS(![BTZipFile isZipFileAtPath:path] && [BTZipFile zipFileWithPath:path error:&error] == nil, "a text is none");
    PASS([BTZipFile zipFileWithPath:@"/nonexistent" error:&error] == nil && [error code] == BTZipFileErrorCannotRead,
         "a missing file");
    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
