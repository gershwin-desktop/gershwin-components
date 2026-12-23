/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class AGAuthor;
@class AGLink;

// Posted on the main thread when an application of an AGAppSource, the
// object, learned its description, license or icon.
extern NSString *const AGAppDidGetDetailsNotification;

// One catalog item: an immutable value object. Every field is derived once
// from the feed dictionary here, so no view ever has to re-derive or guess.
@interface AGApp : NSObject

@property (nonatomic, copy, readonly) NSString *name;      // "Apache_NetBeans", the identifier
@property (nonatomic, copy, readonly) NSString *displayName; // underscores as spaces
@property (nonatomic, copy, readonly) NSString *summary;    // card-length line, nil without a description
@property (nonatomic, copy, readonly) NSString *descriptionText;
@property (nonatomic, copy, readonly) NSArray<NSString *> *categories; // nulls dropped, never nil
@property (nonatomic, copy, readonly) NSArray<AGAuthor *> *authors;    // never nil
@property (nonatomic, copy, readonly) NSString *license;    // raw feed value, nil when absent
@property (nonatomic, copy, readonly) NSArray<AGLink *> *links;        // never nil
@property (nonatomic, strong, readonly) NSURL *iconURL;     // nil when absent or not a bitmap
@property (nonatomic, strong, readonly) NSURL *screenshotURL;
@property (nonatomic, strong, readonly) NSURL *githubURL;
@property (nonatomic, copy, readonly) NSString *githubRepo; // "owner/repo" or nil
@property (nonatomic, strong, readonly) NSURL *downloadPageURL;
@property (nonatomic, strong, readonly) NSURL *catalogPageURL;
@property (nonatomic, readonly) BOOL selfContained;
// Only set when the feed carried the key, so the detail page leaves the row
// out instead of printing "No" for an app that never said anything.
@property (nonatomic, readonly) BOOL selfContainedPresent;
@property (nonatomic, copy, readonly) NSString *glibcRequired;

// Set for an application Build compiles from its sources (an entry of
// Build's catalog) rather than an AppImage of the feed. Get starts Build.
@property (nonatomic, readonly) BOOL buildsFromSource;
// The entry's Name in Build's catalog, which Build is asked to build.
@property (nonatomic, copy, readonly) NSString *buildCatalogName;
@property (nonatomic, strong, readonly) NSURL *sourceURL;

// The application that installs this one in windows of its own, such as
// "Build", and what it is started with; nil for what AppGarden downloads.
@property (nonatomic, copy, readonly) NSString *installingApplication;
@property (nonatomic, copy, readonly) NSArray<NSString *> *installingArguments;

// For the applications of an AGAppSource, which override these.
// More words to find it by, which are not shown; never nil.
@property (nonatomic, copy, readonly) NSArray<NSString *> *keywords;
// The catalog shows group 0, its own applications, before all others.
@property (nonatomic, readonly) NSInteger listGroup;
// Where it is from: the name of a badge shown on its icon, and the word that
// explains the badge. Both are nil for the catalog's own.
@property (nonatomic, copy, readonly) NSString *sourceMarkIconName;
@property (nonatomic, copy, readonly) NSString *sourceMark;

// Rows for the detail page after those it makes itself, each the name of the
// row, its text and, for a link, its NSURL; never nil.
- (NSArray<NSArray *> *)furtherInformation;

// What the button says while it is installed, and the title of the alert
// when that failed.
- (NSString *)installingToolTip;
- (NSString *)installationFailedTitle;

// The picture in what is behind iconURL, or nil when it is not to be shown.
// Called on a background thread.
- (NSData *)pictureInIconData:(NSData *)data;

// Returns nil for an item that has no usable name, which the parser counts
// as skipped instead of failing the whole feed.
- (instancetype)initWithFeedItem:(NSDictionary *)item;

// An entry of Build's catalog (Name, GitURL, Description, Category,
// IconURL, ScreenshotURL); nil without a Name or GitURL. Its name is
// "build:" and the entry's Name, so it never takes the place of an AppImage
// of the same name; an entry without a Category is in "Unknown".
- (instancetype)initWithBuildCatalogEntry:(NSDictionary *)entry;

// The line a card shows of a description; nil without one.
+ (NSString *)summaryOfDescription:(NSString *)descriptionText;

@end
