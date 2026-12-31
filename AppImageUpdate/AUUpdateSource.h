/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The body of a document on the web, or nil with an error. */
typedef NSData *(^AUFetch)(NSString *urlString, NSError **error);

/* Where the update information of an AppImage says the .zsync file is. */
@interface AUUpdateSource : NSObject

/* The URL of the .zsync file, or nil. Forms understood: zsync|URL,
   gh-releases-zsync|owner|repository|tag|pattern and
   pling-v1-zsync|product|pattern. */
+ (NSString *)zsyncURLForUpdateInformation:(NSString *)information
                                     fetch:(AUFetch)fetch
                                     error:(NSError **)error;

@end
