/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BWListEntry.h"

@interface CatalogEntry : NSObject <BWListEntry>

@property (copy) NSString *name;
@property (copy) NSString *gitURL;
@property (copy) NSString *desc;
/* Where the application's icon is; nil when the catalog names none. */
@property (copy) NSString *iconURL;
/* The downloaded icon, set by whoever shows the entry. */
@property (retain) NSImage *icon;
@property (copy) NSString *makefilePath;
/* Branch to clone when the application's port is not on the repository's
   default branch.  Nil means the default branch. */
@property (copy) NSString *branch;
/* YES when the repository ships git submodules that the build needs; the
   clone then passes --recurse-submodules so third_party trees are present. */
@property (assign) BOOL submodules;
/* Extra arguments passed to gmake, e.g. @[@"OMD_SKIP_TESTS=1"].  Needed for
   aggregates that would otherwise build a test subproject the desktop cannot
   satisfy (Apple's XCTest, for one). */
@property (copy) NSArray *makeArgs;
/* Git URLs of libraries the application needs that live in repositories of
   their own.  They are cloned into Libraries/ inside the application's clone,
   where the build compiles and installs them before the application, just as
   it does for libraries a repository carries itself.  They are built in the
   order listed, so a library comes after the ones it needs. */
@property (copy) NSArray *libraries;

+ (NSArray *)loadCatalog;
/* The application an OnDemand placeholder describes under the "build" key of
   its Install.plist, with the keys of a catalog entry; nil without a name or
   a repository. */
+ (CatalogEntry *)entryFromInstallPlist:(NSString *)path;
+ (NSArray *)loadCatalogFromPath:(NSString *)catalogPath;
+ (NSString *)localCatalogPath;
+ (NSString *)catalogCachePath;
+ (NSString *)iconCachePath;
+ (NSString *)remoteCatalogURLString;

/* Clones every entry of libraries into dir/Libraries and configures those
   that need it.  Each line of progress goes to output, which may be nil.
   Returns NO as soon as one clone fails. */
/* Arguments for the git clone of this entry into dir.  Shallow by default;
   repos that vendor their dependencies as git submodules get
   --recurse-submodules so the third_party trees exist before the make runs,
   and an entry with a branch gets --branch.  Every clone site uses this so
   the flags cannot drift. */
- (NSArray *)cloneArgumentsForURL:(NSString *)url directory:(NSString *)dir;

- (BOOL)fetchLibrariesIntoDirectory:(NSString *)dir
                             output:(void (^)(NSString *line))output;

@end
