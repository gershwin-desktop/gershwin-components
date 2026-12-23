/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "AGAppSource.h"

/*
 * The Windows programs Bottler installs, as a source of AppGarden with a
 * category and a mark of its own. Their Get starts Bottler, which asks and
 * shows everything there is to ask and to show about an installation.
 *
 * List and descriptions are Bottler's own, in ~/Library/Caches/Bottler, read
 * and downloaded by Bottler's own classes: what one of the two fetched the
 * other one finds.
 */
@interface AGWindowsCatalog : NSObject <AGAppSource>

/*
 * bottlerPath is Bottler.app, whose list of tested programs is used.
 * cacheDirectory is where Bottler keeps its list, applicationsFolder where it
 * puts applications; nil stands for the usual one. Nil without Bottler. On
 * the main thread.
 */
- (instancetype)initWithBottlerPath:(NSString *)bottlerPath
                     cacheDirectory:(NSString *)cacheDirectory
                 applicationsFolder:(NSString *)applicationsFolder NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/* There is no list yet, or it was downloaded more than six hours ago. */
- (BOOL)isStored;
- (BOOL)isOld;

/*
 * catalog with the programs of the stored list added; nil with an error when
 * the list cannot be read. Left out are drivers and runtimes, programs that
 * failed Bottler's test and those catalog has already. That a program is the
 * same one is only certain when both come from the same GitHub repository.
 * The list tells no repository, but its identifiers begin with the maker:
 * a maker of the same name as the owner of a repository counts, when the
 * program is called like the repository or like the application in catalog.
 * Where the description was fetched, the repositories in it count too.
 *
 * Takes about a second, so call it off the main thread.
 */
- (AGCatalog *)catalogByAddingProgramsToCatalog:(AGCatalog *)catalog error:(NSError **)error;

@end
