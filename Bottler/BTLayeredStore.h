/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTWineStore.h"

/**
 * Applications in layers.  The software for them has everything it needs with
 * it (Layers): Wine, the libraries it uses, from Debian packages, and the
 * loader that starts programs with these and with folders on top of each
 * other.  A Windows that all of them share and that is made
 * once (Base), what the installer added in the application, and what the
 * person changed (Personal), both others below the directory.
 */
@interface BTLayeredStore : BTWineStore
{
    NSString *_libraries;
    NSString *_support;
    NSString *_resources;
}

/** version is the one of Wine, libraries the one of Libraries.plist. */
- (id)initWithDirectory:(NSString *)directory version:(NSString *)version libraries:(NSString *)libraries;

/**
 * The folder with loader, Libraries.plist and Libraries.sites (where the
 * libraries call the kernel), which only installing needs.  The parts are
 * those of Wine and the packages of the list: URL, Size and SHA256, Files, the
 * names of the files that are used, and Links, further names for them.
 */
@property (nonatomic, copy) NSString *resources;

/** The Windows without a program; makes it the first time, which takes seconds. */
- (NSString *)baseFolderWithError:(NSError **)error;

@end
