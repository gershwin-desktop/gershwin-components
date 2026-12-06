/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** Turns the markup a client may put into a notification body into plain
    text: the tags go, the entities they escape come back as the characters
    they stand for.  The notification shows plain text only. */
@interface GWNotificationText : NSObject
+ (NSString *)plainTextFromMarkup:(NSString *)markup;
@end
