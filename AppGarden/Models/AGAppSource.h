/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class AGApp, AGCatalog;

/*
 * A list of applications besides AppGarden's own catalog, which another
 * application installs. All AppGarden knows of it is this and what its
 * subclass of AGApp overrides, so that a source is built in or left out
 * without a change elsewhere.
 */
@protocol AGAppSource <NSObject>

/*
 * Calls completion with catalog and the applications of the source, or with
 * nil when there are none to show, which the source logs. Calls it once more
 * when a newer list arrived afterwards. With isReload the user asked for the
 * newest one. Waits for disk and network, so call it off the main thread;
 * completion is called on the same one.
 */
- (void)addAppsToCatalog:(AGCatalog *)catalog
                isReload:(BOOL)isReload
              completion:(void (^)(AGCatalog *catalog))completion;

/* Where the application is once it was installed, or nil. */
- (NSString *)installedPathForApp:(AGApp *)app;

/*
 * Those of its applications that are there, wherever they were installed
 * from: the objects of catalog, and one of its own for each application that
 * catalog does not have. On the main thread.
 */
- (NSArray<AGApp *> *)installedAppsInCatalog:(AGCatalog *)catalog;

/*
 * The user reads the page of this one: ask how much it downloads, which is
 * told by AGAppDidGetDetailsNotification too. For one at a time, since it is
 * the maker's server that is asked. On the main thread.
 */
- (void)wishForDownloadSizeOfApp:(AGApp *)app;

/*
 * The user looks at these: fetch what is missing about them, one after
 * another in the background, and forget those asked for earlier that were
 * not begun. AGAppDidGetDetailsNotification tells of each. Call it on the
 * main thread.
 */
- (void)wishForDetailsOfApps:(NSArray<AGApp *> *)apps;

@end
