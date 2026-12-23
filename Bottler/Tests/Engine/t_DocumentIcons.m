/* t_DocumentIcons.m - the pictures of document types put into an
   application, and what its Info.plist says about them.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "BTTestIcons.h"
#import "Testing.h"
#import "BTDocumentIcons.h"
#import "BTDocumentTypes.h"
#import "BTPrefix.h"

static BTDocumentType *type(NSString *extension, NSString *path, int number)
{
    return [[[BTDocumentType alloc] initWithName:[extension uppercaseString] extensions:@[extension]
                                       mimeTypes:@[] iconPath:path iconIndex:number openArguments:nil] autorelease];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = newTestFolder();
    NSString *windows = [root stringByAppendingPathComponent:@"Windows"];
    NSString *resources = [root stringByAppendingPathComponent:@"Resources"];
    [fm createDirectoryAtPath:resources withIntermediateDirectories:YES attributes:nil error:NULL];
    putPrefix(windows);
    NSString *programs = [windows stringByAppendingPathComponent:@"drive_c/Program Files/P"];
    [testProgramWithIcons(@[@1, @2, @3, @2]) writeToFile:[programs stringByAppendingPathComponent:@"q.exe"] atomically:YES];
    BTPrefix *prefix = [[[BTPrefix alloc] initWithDirectory:windows wineDirectory:@"/nowhere"] autorelease];

    NSString *program = @"c:\\program files\\P\\Q.EXE";
    NSArray *types = @[type(@"a", program, 1), type(@"b", program, -9), type(@"c", program, 1),
                       type(@"d", program, 3), type(@"e", nil, 0), type(@"f", @"C:\\gone.ico", 0),
                       type(@"g", program, 50), type(@"h", @"C:\\Program Files\\P\\p.exe", 0),
                       type(@"i", @"%SystemRoot%\\x.dll", 0)];
    NSError *error = nil;
    NSArray *infos = [BTDocumentIcons infosForTypes:types prefix:prefix resources:resources error:&error];
    PASS([infos count] == [types count], "every type is declared");
    NSArray *expected = @[@"Document-1.png", @"Document-2.png", @"Document-1.png", @"Document-1.png",
                          @"", @"", @"", @"", @""];
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *info in infos) {
        [names addObject:[info objectForKey:@"NSIcon"] ?: @""];
    }
    PASS_EQUAL(names, expected, "equal pictures share a file; missing and unreadable ones are left out");
    PASS_EQUAL([[fm contentsOfDirectoryAtPath:resources error:NULL] sortedArrayUsingSelector:@selector(compare:)],
               (@[@"Document-1.png", @"Document-2.png"]), "one file for each picture");
    PASS([[NSData dataWithContentsOfFile:[resources stringByAppendingPathComponent:@"Document-1.png"]] length] > 57,
         "with the picture in it");
    PASS_EQUAL([[infos objectAtIndex:1] objectForKey:@"NSUnixExtensions"], @[@"b"], "the order is kept");

    infos = [BTDocumentIcons infosForTypes:types prefix:prefix
                                 resources:[root stringByAppendingPathComponent:@"missing"] error:&error];
    PASS(infos == nil && error != nil, "a folder that cannot be written is an error");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
