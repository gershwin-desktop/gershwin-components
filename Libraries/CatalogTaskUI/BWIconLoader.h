/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The icons of the programs in a list, downloaded when first asked for and
   kept in a directory for the next launch. Main thread only. */
@interface BWIconLoader : NSObject

/* Called on the main thread whenever an icon arrived or changed. */
@property (copy) void (^didLoad)(void);

- (instancetype)initWithCacheDirectory:(NSString *)directory;

/* What is here now, nil if nothing yet; the first call for an address also
   asks the server for it. */
- (NSImage *)iconForURLString:(NSString *)urlString;

@end
