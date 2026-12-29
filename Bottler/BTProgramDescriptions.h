/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCatalogStore.h"

@class BTProgramDescriptions;

@protocol BTProgramDescriptionsDelegate <NSObject>
/** On the main thread, for each program whose description arrived. */
- (void)programDescriptions:(BTProgramDescriptions *)descriptions didGetEntry:(BTCatalogEntry *)entry;
@end

/**
 * What the programs of the list do.  The index does not say it, so it is
 * fetched for each program from its manifest, one at a time in the
 * background, and kept in a file.
 */
@interface BTProgramDescriptions : NSObject
{
    BTCatalogStore *_store;
    NSString *_path;
    NSString *_language;
    NSMutableDictionary *_programs;
    NSMutableSet *_failed;
    NSArray *_wishes;
    BOOL _isWorking;
    BOOL _isChanged;
    id<BTProgramDescriptionsDelegate> _delegate;
}

/** The file every application that shows the list shares, below Bottler's caches. */
+ (NSString *)defaultPath;
/** The person's first one, such as "de" or "en". */
+ (NSString *)defaultLanguage;
/** Keeps them at path in this language; those in another one are dropped. */
- (id)initWithStore:(BTCatalogStore *)store path:(NSString *)path language:(NSString *)language;

/** Not retained; set it on the main thread. */
@property (nonatomic, assign) id<BTProgramDescriptionsDelegate> delegate;

/** One line, or nil when it is not known (yet). */
- (NSString *)descriptionForEntry:(BTCatalogEntry *)entry;
/** As the maker writes it, such as "Proprietary"; nil when it is not known (yet). */
- (NSString *)licenseForEntry:(BTCatalogEntry *)entry;
/**
 * What else the manifest says, as text by its names for it: PackageVersion,
 * ReleaseDate, Publisher, Description (the long one, with its paragraphs),
 * PublisherUrl, PackageUrl, ReleaseNotesUrl, PublisherSupportUrl, PrivacyUrl
 * and LicenseUrl.  Without what it does not say; nil when it is not known (yet).
 */
- (NSDictionary *)detailsForEntry:(BTCatalogEntry *)entry;
/** For BTNativePrograms; nil when they are not known (yet). */
- (NSArray *)repositoriesForEntry:(BTCatalogEntry *)entry;
/** Address of the icon the manifest names; nil without one or when it is not known (yet). */
- (NSString *)iconURLStringForEntry:(BTCatalogEntry *)entry;
/** Checksum of the file there, which is nothing to use with another one. */
- (NSString *)iconSHA256ForEntry:(BTCatalogEntry *)entry;

/**
 * Fetches what is missing for these BTCatalogEntry objects, the first one
 * first.  Forgets what was wished for earlier and has not begun.
 */
- (void)wishForEntries:(NSArray *)entries;
/** Tries again what could not be fetched. */
- (void)forgetFailures;

@end
