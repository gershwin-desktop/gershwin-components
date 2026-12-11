/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "EPUBTOCEntry.h"
#import "EPUBArchive.h"

@interface EPUBBook : NSObject

@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *language;
@property (nonatomic, copy) NSString *publisher;
@property (nonatomic, copy) NSString *coverPath;
// EPUB RS 3.3, 5.5: nil means the reading system MUST assume "default".
@property (nonatomic, copy) NSString *pageProgressionDirection;
@property (nonatomic, copy) NSArray<NSString *> *spine;
@property (nonatomic, copy) NSArray<EPUBTOCEntry *> *tableOfContents;
// EPUB Locators / EPUB 3.3 nav `page-list`: the publisher's print page map.
// Each entry is @{ @"href": <relative ref, may carry #fragment>,
//                   @"label": <page label string, e.g. "1", "iv", "A-12"> }.
// Absent (nil) when the publication ships no page-list.
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, NSString *> *> *pageList;
// The folder the book's files appear to be in.  Nothing is written there:
// EPUBContentData() reads them from the archive while the book is open.
@property (nonatomic, copy, readonly) NSString *extractedRoot;
@property (nonatomic, strong) EPUBArchive *archive;

- (instancetype)initWithEPUBAtPath:(NSString *)epubPath error:(NSError **)error;
- (NSString *)absolutePathForContent:(NSString *)relativePath;
// Closes the book's archive: its files can no longer be read.
- (void)cleanupExtraction;

@end
