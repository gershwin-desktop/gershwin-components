/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Which fonts of the desktop stand in for those every Windows has.  Without
 * rules one font, whatever it is, takes the place of all of them, also of
 * those with equally wide letters.  Fonts.plist holds dictionaries with
 * Fonts (the first one that is installed is used), InsteadOf and Reason.
 */
@interface BTFontRules : NSObject

/** The rules as text for the settings of the user in a Windows folder; nil when they make no sense. */
+ (NSString *)registryTextWithRules:(NSArray *)rules error:(NSError **)error;

@end
