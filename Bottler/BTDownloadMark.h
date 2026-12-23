/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** The note web browsers leave on a file they downloaded. */
@interface BTDownloadMark : NSObject

/** Where the file came from; nil when it has no such note. */
+ (NSString *)addressOfFileAtPath:(NSString *)path;
/** The part of an address a person can judge: "example.com". */
+ (NSString *)siteOfAddress:(NSString *)address;

@end
