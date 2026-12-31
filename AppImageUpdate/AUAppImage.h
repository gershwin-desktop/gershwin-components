/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What an AppImage says about itself, or the ISO image of an operating system
   that names its updates the same way. */
@interface AUAppImage : NSObject

/* nil when the AppImage has none. */
@property (nonatomic, readonly) NSString *updateInformation;

/* The OpenPGP signature of the AppImage and the key it was made with, nil
   when it is not signed. The signature is over the digest of the file with
   the two ranges, {offset, length}, read as zeros. */
@property (nonatomic, readonly) NSData *signature;
@property (nonatomic, readonly) NSData *signingKey;
@property (nonatomic, readonly) NSArray *zeroedRanges;

/* nil when the file cannot be read or is neither an AppImage nor an ISO image
   with update information. */
+ (instancetype)appImageAtPath:(NSString *)path;

@end
