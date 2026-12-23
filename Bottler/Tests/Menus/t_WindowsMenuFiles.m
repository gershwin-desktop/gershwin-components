/* t_WindowsMenuFiles.m - the built Windows files belong to the sources beside
   them.  When this fails, run "gmake windows-helpers" in WindowsMenus. */

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include <openssl/evp.h>

static NSString *checksum(NSData *data)
{
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int length = 0;
    NSMutableString *text = [NSMutableString string];
    EVP_Digest([data bytes], [data length], digest, &length, EVP_sha256(), NULL);
    for (unsigned int i = 0; i < length; i++) {
        [text appendFormat:@"%02x", digest[i]];
    }
    return text;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *folder = @"../../WindowsMenus";
    NSString *list = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"Checksums"]
                                               encoding:NSUTF8StringEncoding error:NULL];
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *line in [list componentsSeparatedByString:@"\n"]) {
        if ([line length] == 0) {
            continue;
        }
        NSString *name = [line substringFromIndex:66];
        NSData *data = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:name]];
        [names addObject:name];
        PASS_EQUAL(checksum(data), [line substringToIndex:64], "%s is as it was built", [name UTF8String]);
        if ([name hasPrefix:@"Built/"]) {
            PASS([data length] > 1024 && [data length] < 50 * 1024, "%s is small", [name UTF8String]);
        }
    }
    for (NSString *directory in @[@"", @"Built"]) {
        NSString *path = [folder stringByAppendingPathComponent:directory];
        for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL]) {
            NSString *name = [directory stringByAppendingPathComponent:file];
            if (![file isEqual:@"Checksums"] && ![file isEqual:@"Built"]) {
                PASS([names containsObject:name], "%s is among the checked files", [name UTF8String]);
            }
        }
    }
    PASS([names count] == 9, "all files are in the list");
    [pool release];
    return 0;
}
