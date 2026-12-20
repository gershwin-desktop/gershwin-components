/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "LibraryBook.h"

// How a page is scaled into the window; stored in LibraryBook.comicFit.
enum
{
  ComicFitWindow = 0,   // whole page visible
  ComicFitWidth = 1,    // page as wide as the window, scrolls down
  ComicFitActual = 2    // one image pixel per point
};

/// Reads a comic book (CBZ, CBR, CB7): one window, pages shown one or two at
/// a time, optionally right to left for manga.
@interface ComicReaderController : NSWindowController

/// nil when the archive cannot be read; the user has been told why.
- (instancetype)initWithLibraryBook:(LibraryBook *)book;
- (void)show;

@property (nonatomic, readonly, strong) LibraryBook *libraryBook;

@end
