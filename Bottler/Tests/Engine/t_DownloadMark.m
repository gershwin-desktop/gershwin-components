/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BTDownloadMark.h"

#ifdef __linux__
#include <sys/xattr.h>
#endif

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    PASS_EQUAL([BTDownloadMark siteOfAddress:@"https://www.example.com/a/setup.exe"], @"example.com", "the site");
    PASS_EQUAL([BTDownloadMark siteOfAddress:@"https://dl.example.com:8080/x"], @"dl.example.com", "without port");
    PASS([BTDownloadMark siteOfAddress:@""] == nil && [BTDownloadMark siteOfAddress:@"no address"] == nil, "no site");
#ifdef __linux__
    /* Not in /tmp: a file system in memory may have no such notes. */
    NSString *path = [[[NSFileManager defaultManager] currentDirectoryPath]
        stringByAppendingPathComponent:@"obj/t_DownloadMark.exe"];
    [[NSData data] writeToFile:path atomically:NO];
    PASS([BTDownloadMark addressOfFileAtPath:path] == nil, "an ordinary file");
    const char *address = "https://example.com/setup.exe";
    if (setxattr([path fileSystemRepresentation], "user.xdg.origin.url", address, strlen(address), 0) == 0) {
        PASS_EQUAL([BTDownloadMark addressOfFileAtPath:path], @"https://example.com/setup.exe", "a downloaded file");
        setxattr([path fileSystemRepresentation], "user.xdg.origin.url", "\xff\xfe", 2, 0);
        PASS_EQUAL([BTDownloadMark addressOfFileAtPath:path], @"", "a damaged note still counts");
    }
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
#endif
    PASS([BTDownloadMark addressOfFileAtPath:@"/no such file"] == nil, "no file");
    [pool release];
    return 0;
}
