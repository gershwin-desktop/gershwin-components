/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class AGApp, AGCatalog;

/*
 * The applications Build compiles from source, from Build's catalog
 * (Build/Resources/Catalog.plist on the dev branch). AppGarden lists them
 * next to the AppImages only on a computer with a developer setup, which
 * /Developer/Library/Sources marks; their Get starts Build.
 *
 * The catalog is kept where Build keeps it,
 * ~/Library/Caches/io.github.gershwin-desktop.Build/Catalog.plist with its
 * ETag beside it, so Build finds every entry AppGarden shows. A copy younger
 * than six hours is used as it is; an older one is revalidated by its ETag.
 */
@interface AGBuildCatalog : NSObject

/* The folder whose presence turns the source applications on; the
   AGSourcesPath default overrides it for tests. */
+ (NSString *)sourcesPath;
+ (BOOL)sourcesAvailable;

/* The applications of a catalog document (an array of dictionaries); bad
   entries are skipped. */
+ (NSArray<AGApp *> *)appsFromEntries:(id)entries;

/* catalog with apps added; the fetch date stays the catalog's. */
+ (AGCatalog *)catalog:(AGCatalog *)catalog addingApps:(NSArray<AGApp *> *)apps;

/* Reads Build's catalog, fetching it first when the copy is missing or
   old. Blocks; call it off the main thread. Empty when there is none. */
+ (NSArray<AGApp *> *)loadApps;

/* Where Build keeps its catalog. */
+ (NSString *)cachePath;

/* The folders Build's install puts an application into, in the order Build
   itself searches them: each domain's Applications and
   Library/CoreServices/Applications, then the desktop's fixed ones. */
+ (NSArray<NSString *> *)applicationRoots;

/* <name>.app in one of roots, directly or one folder down, else nil. */
+ (NSString *)installedAppPathForName:(NSString *)name inRoots:(NSArray<NSString *> *)roots;

/* The same in applicationRoots. */
+ (NSString *)installedAppPathForName:(NSString *)name;

@end
