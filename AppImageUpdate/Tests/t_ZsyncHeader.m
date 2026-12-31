/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUZsyncHeader.h"

static AUZsyncHeader *parse(NSString *text)
{
    return [AUZsyncHeader headerWithData:[text dataUsingEncoding:NSUTF8StringEncoding] error:NULL];
}

#define SHA @"4E7E4ACD7D7AD8350D8C58602361CCA2EDC86C06"

int main(void)
{
    @autoreleasepool {
        START_SET("zsync header")
        NSString *good = [NSString stringWithFormat:@"zsync: 0.6.2\nFilename: App-2.AppImage\n"
                                                    @"Length: 40960\nURL: App-2.AppImage\n"
                                                    @"SHA-1: %@\n\nbinary", SHA];
        AUZsyncHeader *header = parse(good);
        PASS_EQUAL([header filename], @"App-2.AppImage", "file name");
        PASS([header length] == 40960, "length");
        PASS_EQUAL([header sha1], [SHA lowercaseString], "digest in lower case");
        PASS_EQUAL([header URLString], @"App-2.AppImage", "URL");

        NSString *path = [good stringByReplacingOccurrencesOfString:@"Filename: App"
                                                         withString:@"Filename: ../App"];
        PASS(parse(path) == nil, "a path is not a file name");
        PASS(parse([good stringByReplacingOccurrencesOfString:@"Length: 40960\n" withString:@""]) == nil,
             "no length");
        PASS(parse(@"<html>Sign in</html>\n\n") == nil, "a web page is no control file");
        PASS(parse(@"") == nil, "empty data");
        NSError *error = nil;
        [AUZsyncHeader headerWithData:[NSData data] error:&error];
        PASS(error != nil && [[error localizedDescription] length] > 0, "an error says why");
        END_SET("zsync header")
    }
    return 0;
}
