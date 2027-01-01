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
 * person changed (Personal).
 *
 * Layers and Base are either the person's own or shared by all users of the
 * computer; the person's own ones are used first, each by itself.  Shared ones
 * belong to the administrator.  Personal is always the person's.
 */
@interface BTLayeredStore : BTWineStore
{
    NSString *_libraries;
    NSString *_systemDirectory;
    NSString *_support;
    BTAdministrator *_administrator;
}

/**
 * The person's folder and the one of all users; version is the one of Wine,
 * libraries the one of Libraries.plist.
 *
 * The source folders also have Libraries.plist, with Libraries.sites (where
 * the libraries call the kernel) beside it, and one of them the loader.  Its
 * packages have URL, Size and SHA256, Files, the names of the files that are
 * used, and Links, further names for them.
 */
- (id)initWithDirectory:(NSString *)directory systemDirectory:(NSString *)systemDirectory
                version:(NSString *)version libraries:(NSString *)libraries;

/** The Windows without a program, or nil; prepareWithError: makes it, which takes seconds. */
- (NSString *)baseFolder;

@end
