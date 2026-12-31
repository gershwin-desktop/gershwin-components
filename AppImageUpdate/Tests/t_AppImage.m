/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUAppImage.h"
#import "TestELF.h"

int main(void)
{
    @autoreleasepool {
        START_SET("AppImage reading")
        NSString *folder = TestFolder();
        NSString *path = [folder stringByAppendingPathComponent:@"a.AppImage"];
        [TestAppImage(@[ @[ @".upd_info", TestText(@"zsync|http://x/y.zsync", 1024) ],
                         @[ @".sha256_sig", TestText(@"SIGNATURE", 32) ],
                         @[ @".sig_key", TestText(@"KEY", 32) ] ], [NSData data])
            writeToFile:path atomically:NO];
        AUAppImage *image = [AUAppImage appImageAtPath:path];
        PASS_EQUAL([image updateInformation], @"zsync|http://x/y.zsync", "update information");
        PASS_EQUAL([image signature], [@"SIGNATURE" dataUsingEncoding:NSASCIIStringEncoding],
                   "signature");
        PASS_EQUAL([image signingKey], [@"KEY" dataUsingEncoding:NSASCIIStringEncoding], "key");
        PASS([[image zeroedRanges] count] == 2, "both signature sections are left out of the digest");

        [TestAppImage(@[ @[ @".upd_info", TestText(@"", 64) ] ], [NSData data])
            writeToFile:path atomically:NO];
        image = [AUAppImage appImageAtPath:path];
        PASS(image != nil && [image updateInformation] == nil && [image signature] == nil,
             "empty sections count as absent");

        [[@"#!/bin/sh\necho no\n" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path atomically:NO];
        PASS([AUAppImage appImageAtPath:path] == nil, "a script is not an AppImage");
        [[NSData data] writeToFile:path atomically:NO];
        PASS([AUAppImage appImageAtPath:path] == nil, "an empty file is not an AppImage");
        PASS([AUAppImage appImageAtPath:@"/nonexistent"] == nil, "a missing file");

        NSMutableData *iso = [NSMutableData dataWithData:TestText(@"\x7f" @"ELF", 64)];
        memcpy((char *)[iso mutableBytes] + 8, "AI\x01", 3);
        [iso increaseLengthBy:33651 - 64];
        [iso appendData:TestText(@"zsync|http://x/iso.zsync", 512)];
        [iso writeToFile:path atomically:NO];
        PASS_EQUAL([[AUAppImage appImageAtPath:path] updateInformation], @"zsync|http://x/iso.zsync",
                   "type 1 AppImage");

        /* The images of operating systems begin with boot code. */
        NSData *(^plainISO)(NSData *) = ^(NSData *field) {
            NSMutableData *data = [NSMutableData dataWithLength:32768 + 2048];
            memcpy((char *)[data mutableBytes] + 32768, "\x01" "CD001\x01", 7);
            [data replaceBytesInRange:NSMakeRange(33651, 512) withBytes:[field bytes]];
            return (NSData *)data;
        };
        NSString *source = @"gh-releases-zsync|o|r|debian-dev|gershwin-*-x86_64.iso.zsync";
        [plainISO(TestText(source, 512)) writeToFile:path atomically:NO];
        PASS_EQUAL([[AUAppImage appImageAtPath:path] updateInformation], source,
                   "an ISO image that is no application");
        [plainISO(TestText(@"", 512)) writeToFile:path atomically:NO];
        PASS([AUAppImage appImageAtPath:path] == nil, "an ISO image that says nothing");
        [plainISO([[@"" stringByPaddingToLength:512 withString:@" " startingAtIndex:0]
            dataUsingEncoding:NSASCIIStringEncoding]) writeToFile:path atomically:NO];
        PASS([AUAppImage appImageAtPath:path] == nil, "nor one with an empty field of spaces");
        [plainISO(TestText(@"ISO MD5SUM = 0123;SKIPSECTORS = 15;", 512)) writeToFile:path atomically:NO];
        PASS([AUAppImage appImageAtPath:path] == nil, "nor one with a checksum in that place");
        [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
        END_SET("AppImage reading")
    }
    return 0;
}
