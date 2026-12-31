/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** The unpacked files of a bundle, as they lie below its Contents/Root. */
@interface GWBundleTree : NSObject

- (instancetype)initWithRoot:(NSString *)root;

/**
 * Packages link to absolute names, which the kernel would follow out of the
 * bundle.
 */
- (BOOL)relativizeLinksWithError:(NSError **)error;

/*
 * The system's copy of a library wins over the one a package brought, except
 * for those in kept, whose files stay under whatever full version they carry.
 */
- (BOOL)removeLibrariesNamed:(NSSet *)names
                     keeping:(NSSet *)kept
                       error:(NSError **)error;

@end
