/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * The icons in the files Windows programs name for their documents: .ico,
 * programs and libraries, and the .icl collections of 16-bit Windows.
 *
 * Nothing in the file is trusted: what points outside of it is skipped, and
 * no memory is allocated by a size it claims.
 */
@interface BTIconFile : NSObject

/**
 * The largest readable picture of an icon as PNG, or nil.  As in the
 * registry, index is the icon's place in the file, or below zero its
 * resource number.  An .ico file is a single icon, whatever the index.
 */
+ (NSData *)PNGDataOfIcon:(int)index inData:(NSData *)data;
+ (NSData *)PNGDataOfIcon:(int)index inFile:(NSString *)path;

@end
