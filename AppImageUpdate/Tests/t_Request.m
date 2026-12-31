/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUError.h"
#import "AURequest.h"
#import "TestELF.h"

#define ZSYNC(name) [NSString stringWithFormat:@"zsync: 0.6.2\nFilename: %@\nLength: 4\n" \
    @"URL: http://x/%@\nSHA-1: 0000000000000000000000000000000000000000\n\n", name, name]

static void save(NSString *path, id content)
{
    NSData *data = [content isKindOfClass:[NSData class]]
        ? content : [content dataUsingEncoding:NSUTF8StringEncoding];
    [data writeToFile:path atomically:NO];
}

static AURequest *request(NSString *path, NSError **error)
{
    return [AURequest requestForPath:path error:error];
}

int main(void)
{
    @autoreleasepool {
        START_SET("what a chosen file means")
        NSString *d = TestFolder();
        NSString *(^in)(NSString *) = ^(NSString *n) { return [d stringByAppendingPathComponent:n]; };
        NSError *error = nil;

        save(in(@"A.AppImage"), TestAppImage(@[ @[ @".upd_info", TestText(@"zsync|http://x/a", 64) ] ],
                                              [NSData data]));
        AURequest *r = request(in(@"A.AppImage"), &error);
        PASS_EQUAL([r updateInformation], @"zsync|http://x/a", "AppImage with update information");
        PASS_EQUAL([r seedPath], in(@"A.AppImage"), "its data is reused");
        PASS([r zsyncPath] == nil, "the embedded information wins");
        PASS_EQUAL([r displayName], @"A", "shown without extension");

        save(in(@"data.img"), @"data");
        save(in(@"data.img.zsync"), ZSYNC(@"data.img"));
        r = request(in(@"data.img"), &error);
        PASS_EQUAL([r zsyncPath], in(@"data.img.zsync"), "file with a .zsync beside it");

        save(in(@"other.bin"), @"data");
        save(in(@"control.zsync"), ZSYNC(@"other.bin"));
        PASS_EQUAL([[request(in(@"other.bin"), &error) zsyncPath] lastPathComponent], @"control.zsync",
                   "a .zsync that names the file");

        r = request(in(@"data.img.zsync"), &error);
        PASS_EQUAL([r seedPath], in(@"data.img"), "a .zsync file updates what it names");
        save(in(@"new.zsync"), ZSYNC(@"not-here.AppImage"));
        r = request(in(@"new.zsync"), &error);
        PASS(r != nil && [r seedPath] == nil, "a .zsync for a file not there downloads it");

        save(in(@"plain.txt"), @"text");
        error = nil;
        PASS(request(in(@"plain.txt"), &error) == nil && [error code] == AUErrorNotUpdatable,
             "a file without any update source");
        PASS([[error localizedRecoverySuggestion] containsString:@"ISO image"],
             "the reason names ISO images as well");
        save(in(@"B.AppImage"), TestAppImage(@[], [NSData data]));
        error = nil;
        PASS(request(in(@"B.AppImage"), &error) == nil && [error code] == AUErrorNoUpdateInformation,
             "an AppImage without update information");
        PASS(![[error localizedRecoverySuggestion] containsString:@"zsync"],
             "which is explained without control files");
        save(in(@"Broken.AppImage"), @"junk");
        error = nil;
        PASS(request(in(@"Broken.AppImage"), &error) == nil && [error code] == AUErrorNotUpdatable
                 && ![[error localizedRecoverySuggestion] containsString:@"zsync"],
             "nor for a damaged AppImage");
        error = nil;
        PASS(request(in(@"gone"), &error) == nil && [error code] == AUErrorNotFound, "missing file");
        save(in(@"A.AppImage.zs-old"), @"x");
        PASS(request(in(@"A.AppImage.zs-old"), &error) == nil, "a backup is not updated");
        PASS(request(d, &error) == nil, "a folder");
        save(in(@"broken.zsync"), @"junk");
        error = nil;
        PASS(request(in(@"broken.zsync"), &error) == nil && [error code] == AUErrorBadControlFile,
             "damaged .zsync");
        [[NSFileManager defaultManager] removeItemAtPath:d error:NULL];
        END_SET("what a chosen file means")

        START_SET("what is offered for which file")
        /* the test runs in Tests/ */
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:@"../UpdateInfo.plist"];
        PASS_EQUAL([info objectForKey:@"CFBundleName"], @"Update", "the application is named Update");
        NSMutableDictionary *roles = [NSMutableDictionary dictionary];
        for (NSDictionary *type in [info objectForKey:@"NSTypes"]) {
            for (NSString *extension in [type objectForKey:@"NSUnixExtensions"]) {
                [roles setObject:[type objectForKey:@"CFBundleTypeRole"]
                          forKey:[extension lowercaseString]];
            }
        }
        NSArray *types = [AURequest chosenFileTypes];
        PASS([types containsObject:@"iso"] && [types containsObject:@"ISO"],
             "the open panel takes ISO images");
        PASS([types containsObject:@"AppImage"] && [types containsObject:@"appimage"],
             "and AppImages in both spellings");
        PASS_EQUAL([roles objectForKey:@"iso"], @"None",
                   "Open With offers it for ISO images, without becoming their application");
        PASS_EQUAL([roles objectForKey:@"appimage"], @"None", "and for AppImages");
        PASS_EQUAL([roles objectForKey:@"zsync"], @"Editor", "it opens .zsync files");
        END_SET("what is offered for which file")

        START_SET("what is said when done")
        PASS_EQUAL([AURequest displayNameOfFile:@"/a/Tool-2.AppImage"], @"Tool-2",
                   "the file found to be the newest is named without extension");
        PASS_EQUAL([AURequest displayNameOfFile:@"/a/system-2.iso"], @"system-2.iso",
                   "other files by their whole name");
        PASS([AURequest offersToOpenFile:@"/a/Tool-2.AppImage"], "an application can be opened");
        PASS(![AURequest offersToOpenFile:@"/a/system-2.iso"]
                 && ![AURequest offersToOpenFile:@"/a/SYSTEM-2.ISO"],
             "an ISO image is neither opened nor shown");
        END_SET("what is said when done")
    }
    return 0;
}
