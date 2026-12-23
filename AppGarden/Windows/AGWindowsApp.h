/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGApp.h"

@class AGWindowsIcon;

/* The category of these programs, which is also the mark they carry. */
extern NSString *const AGWindowsCategory;

/*
 * A program of Bottler's list. Bottler is asked for it by its identifier.
 */
@interface AGWindowsApp : AGApp

/*
 * Nil without an identifier or a name. The summary stands in until the
 * description is known. The name is "windows:" and the identifier, so it
 * never takes the place of an application of the catalog.
 */
- (instancetype)initWithIdentifier:(NSString *)identifier
                       displayName:(NSString *)displayName
                             maker:(NSString *)maker
                           summary:(NSString *)summary
                          keywords:(NSArray<NSString *> *)keywords
                  taggedOpenSource:(BOOL)taggedOpenSource
                            tested:(BOOL)tested;

/*
 * An application Bottler made that is in no list, such as one from a program
 * file the user had. Nil when info, its Info.plist, is not from Bottler.
 */
- (instancetype)initWithInstalledPath:(NSString *)path info:(NSDictionary *)info;

/* Nil for one that is in no list. */
@property (nonatomic, copy, readonly) NSString *identifier;
/* Only set for one that is in no list. */
@property (nonatomic, copy, readonly) NSString *installedPath;

/* The list says that the license is an open one. Such programs come after
   all others, since most have a version for this system. Many open programs
   carry no such tag, so NO means "not known". */
@property (nonatomic, readonly) BOOL taggedOpenSource;

/* It worked in our own test. Such programs come before all others, except
   for those tagged as open source. */
@property (nonatomic, readonly, getter=isTested) BOOL tested;

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSString *displayName;
@property (nonatomic, copy, readonly) NSString *summary;
@property (nonatomic, copy, readonly) NSString *descriptionText;
@property (nonatomic, copy, readonly) NSArray<NSString *> *categories;
@property (nonatomic, copy, readonly) NSArray<AGAuthor *> *authors;
@property (nonatomic, copy, readonly) NSString *license;
@property (nonatomic, copy, readonly) NSArray<AGLink *> *links;
@property (nonatomic, copy, readonly) NSString *installingApplication;
@property (nonatomic, copy, readonly) NSArray<NSString *> *installingArguments;
@property (nonatomic, copy, readonly) NSArray<NSString *> *keywords;

/* What the maker says, which arrives after the list; nil leaves what is
   there. details are those of BTProgramDescriptions. On the main thread once
   the application is shown. */
- (void)takeDescription:(NSString *)description
                license:(NSString *)license
                details:(NSDictionary<NSString *, NSString *> *)details;

/* Bytes of the program alone, without what is downloaded once for all Windows
   programs: 0 while it is not known, negative when the server does not tell. */
@property (nonatomic) long long downloadSize;

/* Arrives after the list too, and is what iconURL and pictureInIconData:
   answer with. */
@property (strong) AGWindowsIcon *icon;

@end
