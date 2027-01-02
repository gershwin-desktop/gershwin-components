/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface DUFiler : NSObject

// Shows the folder in a window of Filer and brings that to the front. Filer
// answers as soon as it accepted the request.
+ (BOOL)openFolder:(NSString *)path error:(NSError **)error;

@end
