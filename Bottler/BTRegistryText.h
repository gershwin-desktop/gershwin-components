/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * The text of Wine's registry files (system.reg, user.reg).  Reading or
 * changing them takes no Wine process, which would cost a second, but is
 * right only while no Wine runs in that Windows folder.
 */
@interface BTRegistryText : NSObject

/**
 * The text with one number set.  The key is written with single
 * backslashes, as in "Control Panel\Desktop", and added when missing.
 */
+ (NSString *)text:(NSString *)text
  bySettingNumber:(unsigned int)number
          forName:(NSString *)name
              key:(NSString *)key;

/**
 * Strings and numbers of every key that begins with the prefix, by the rest
 * of the key's name, then by value name in lower case; "" is the default
 * value.  A value of another kind is NSNull: that it is there can matter.
 */
+ (NSDictionary *)valuesInText:(NSString *)text belowKey:(NSString *)prefix;
/** The same for every key that ends so, by what comes before. */
+ (NSDictionary *)valuesInText:(NSString *)text ofKeysEndingWith:(NSString *)suffix;

@end
