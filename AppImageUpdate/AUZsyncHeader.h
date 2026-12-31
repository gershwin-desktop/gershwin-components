/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The text part of a .zsync control file. */
@interface AUZsyncHeader : NSObject

/* The name of the file the control file describes. Never a path. */
@property (nonatomic, readonly) NSString *filename;
/* 40 hexadecimal digits, lower case. */
@property (nonatomic, readonly) NSString *sha1;
@property (nonatomic, readonly) long long length;
/* The first URL, as written: absolute, or relative to the control file. */
@property (nonatomic, readonly) NSString *URLString;

+ (instancetype)headerWithData:(NSData *)data error:(NSError **)error;

@end
