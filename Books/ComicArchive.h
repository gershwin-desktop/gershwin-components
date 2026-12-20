/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * A comic book archive (CBZ, CBR, CB7, CBT): any container libarchive
 * reads, judged by its content and not by its extension, since many .cbr
 * files are ZIPs.  The pages are the image files in natural name order
 * ("2.png" before "10.png"); metadata, hidden files and __MACOSX
 * resource forks are not pages.  Pages are read on demand, never
 * unpacked to disk.
 */
@interface ComicArchive : NSObject

/// Whether the file name has a comic book extension (cbz cbr cb7 cbt).
+ (BOOL)isComicPath:(NSString *)path;

/// A readable title from the file name: no extension, underscores as spaces.
+ (NSString *)titleForPath:(NSString *)path;

/// Whether an entry name is a page: an image, not hidden, not a resource fork.
+ (BOOL)isPageName:(NSString *)name;

/// Reads the archive's directory; nil, with an error, when libarchive cannot
/// read it, it is encrypted, or it holds no image.
+ (instancetype)archiveAtPath:(NSString *)path error:(NSError **)error;

/// The page names inside the archive, in reading order.
@property (nonatomic, readonly) NSArray<NSString *> *pageNames;

/// A page's bytes; nil, with an error, when it cannot be read.
- (NSData *)dataForPageAtIndex:(NSUInteger)index error:(NSError **)error;

/// The title from ComicInfo.xml, or nil.
@property (nonatomic, readonly, copy) NSString *title;

@end
