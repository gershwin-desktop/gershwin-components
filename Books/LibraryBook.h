/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface LibraryBook : NSObject <NSCoding>

@property (nonatomic, copy) NSString *epubPath;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *author;
// The book's cover, copied out of the EPUB into the Covers folder next to
// the library, so the shelf can show it without opening the book; nil when
// the book has none.
@property (nonatomic, copy) NSString *coverPath;
// YES once the cover was looked for in the EPUB; libraries from before
// covers were kept say NO, and their covers are fetched once.
@property (nonatomic, assign) BOOL coverChecked;
@property (nonatomic, copy) NSDate *addedDate;
@property (nonatomic, assign) NSUInteger lastSpreadIndex;
@property (nonatomic, assign) CGFloat fontSize;
@property (nonatomic, assign) NSInteger theme;
// Page-number footer mode: 0 = calculated, 1 = authored page-list, 2 = off.
// Mirrors EPUBPageNumberMode; kept as NSInteger for NSCoding simplicity.
@property (nonatomic, assign) NSInteger pageNumberMode;
// Reader presentation settings (persisted per book).
@property (nonatomic, assign) CGFloat lineSpacing;   // extra inter-line leading, points
@property (nonatomic, assign) CGFloat pageMargin;     // text inset from page edge, points
@property (nonatomic, copy) NSString *fontFamily;     // nil = book default face

// Comic book (CBZ/CBR) reading settings; lastSpreadIndex holds the page.
@property (nonatomic, assign) BOOL comicTwoPage;
@property (nonatomic, assign) BOOL comicRightToLeft;
@property (nonatomic, assign) NSInteger comicFit;     // ComicFit* in ComicReaderController.h
// YES when the file is a comic book archive and not an EPUB.
@property (nonatomic, readonly) BOOL isComic;

// Whether the cover still has to be looked for: never looked for, or a comic
// book that has none because its file could not be read when it was added
// (an incomplete download).
- (BOOL)needsCover;

- (instancetype)initWithEpubPath:(NSString *)path;
- (NSString *)displayTitle;
- (NSString *)displayAuthor;
// Opens the EPUB again and keeps a copy of its cover; slow, so callers run it
// off the main thread.
- (void)refreshCover;
// Where a book's covers are kept: Books/Covers in Application Support.
+ (NSString *)coverDirectory;

@end
