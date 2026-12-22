/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTDocumentIconsErrorDomain;

@class BTPrefix;

/** Puts the pictures a program made for its documents into its application. */
@interface BTDocumentIcons : NSObject

/**
 * Writes one PNG file for each different picture of the given
 * BTDocumentTypes into the application's Resources folder and returns the
 * array for NSTypes.  A type whose picture is missing or unreadable is
 * declared without one, and the desktop draws its documents.  Nil when a
 * file cannot be written.
 */
+ (NSArray *)infosForTypes:(NSArray *)types
                    prefix:(BTPrefix *)prefix
                 resources:(NSString *)folder
                     error:(NSError **)error;

@end
