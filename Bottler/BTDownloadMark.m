/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDownloadMark.h"

#include <sys/types.h>
#if defined(__linux__)
#include <sys/xattr.h>
#elif defined(__FreeBSD__)
#include <sys/extattr.h>
#endif

@implementation BTDownloadMark

+ (NSString *)addressOfFileAtPath:(NSString *)path
{
    /* Longer ones are cut by the browsers themselves. */
    char value[4096];
    ssize_t length = -1;
#if defined(__linux__)
    length = getxattr([path fileSystemRepresentation], "user.xdg.origin.url", value, sizeof(value));
#elif defined(__FreeBSD__)
    length = extattr_get_file([path fileSystemRepresentation], EXTATTR_NAMESPACE_USER, "xdg.origin.url",
                              value, sizeof(value));
#else
    (void)path;
#endif
    if (length < 0) {
        return nil;
    }
    /* A note that is no text still says that the file was downloaded. */
    NSString *address = [[[NSString alloc] initWithBytes:value length:(NSUInteger)length
                                                encoding:NSUTF8StringEncoding] autorelease];
    return address != nil ? address : @"";
}

+ (NSString *)siteOfAddress:(NSString *)address
{
    NSString *host = [[NSURL URLWithString:address] host];
    if ([host length] == 0) {
        return nil;
    }
    return [host hasPrefix:@"www."] ? [host substringFromIndex:4] : host;
}

@end
