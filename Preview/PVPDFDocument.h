/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPDFDocument: an open PDF. Pages are rendered by Poppler when they are
 * first shown, at the resolution they are shown at, and the last few are
 * kept; so are the thumbnails and each page's text.
 *
 * Its pages are a list of PVPage (PVPageList.h): pages of the file opened,
 * or of others pasted in, each turned by quarters the person chose. Save
 * writes that list with PVPDFWriter.
 *
 * Points on a page are PDF points from the top left of the page as it is
 * shown, turned as the person turned it (quarters clockwise).
 */

#ifndef _PV_PDF_DOCUMENT_H_
#define _PV_PDF_DOCUMENT_H_

#import <AppKit/AppKit.h>
#import "PVPoppler.h"

/* A search match: a page and where on it. */
@interface PVMatch : NSObject
{
@public
  int page;
  NSRect rect;			/* unturned */
}
@end

/* A page's text: its glyphs in reading order. */
@interface PVPageText : NSObject
{
@public
  PVText text;
}
/* The glyph nearest point (unturned), or -1 when the page has none. */
- (int) glyphNearest: (NSPoint)point;
/* The glyphs from to to, as text, with spaces and line breaks. */
- (NSString *) stringFrom: (int)from to: (int)to;
@end

@class PVPDFFile;
@class PVPage;

/* Posted when the pages change (an edit, undo, a save). */
extern NSString *const PVPDFDocumentPagesChangedNotification;

@interface PVPDFDocument : NSObject
{
  NSString *path;
  PVPDFFile *primary;		/* the file opened: its catalog and info */
  NSArray *pages;		/* PVPage, as shown and as saved */
  NSMutableDictionary *renders;	/* "page dpi" -> NSBitmapImageRep */
  NSMutableArray *renderOrder;
  NSMutableDictionary *thumbs;	/* page key -> NSBitmapImageRep */
  NSMutableDictionary *texts;	/* page text key -> PVPageText */
}
/* nil when it can't be opened; *locked when it needs a password. */
+ (PVPDFDocument *) documentWithPath: (NSString *)path locked: (BOOL *)locked;
/* The same, for an encrypted PDF: *locked stays YES when `password` is
   wrong. The password is used to open the file and not kept. */
+ (PVPDFDocument *) documentWithPath: (NSString *)path
                            password: (NSString *)password
                              locked: (BOOL *)locked;
/* The pages of a PDF in memory (pasted or dropped) or in a file (to
   insert), ready to show; nil when Poppler can't open it or it is
   locked. */
+ (NSArray *) pagesOfPDFData: (NSData *)data;
+ (NSArray *) pagesOfPDFAtPath: (NSString *)path locked: (BOOL *)locked;

- (NSString *) path;
- (PVPDFFile *) primaryFile;
- (int) pageCount;

/* The pages, in order (PVPage). Setting them is how every page edit is
   made; undo sets the old list again. */
- (NSArray *) pages;
- (void) setPages: (NSArray *)newPages;
/* Why the pages can't be edited (an encrypted or unreadable file), or
   nil when they can. */
- (NSString *) whyPagesCannotBeEdited: (NSArray *)somePages;
/* A new PDF of somePages, for Save, Copy and Export; nil and *error
   when it can't be written. */
- (NSData *) PDFDataWithPages: (NSArray *)somePages error: (NSError **)error;
/* Writes the pages to path and goes on with that file, as Save and Save
   As do. */
- (BOOL) saveToPath: (NSString *)newPath error: (NSError **)error;

/* As shown: turned. */
- (NSSize) sizeOfPage: (int)page;
/* Before the person's turning. */
- (NSSize) unturnedSizeOfPage: (int)page;
/* Quarter turns the person gave the page. */
- (int) quartersOfPage: (int)page;
/* Names the page as it looks, for caching what is drawn of it: the same
   for the same page turned the same, wherever it moves. */
- (NSString *) keyOfPage: (int)page;

/* The same for a page object, which keeps naming the same page while
   pages move. */
- (NSString *) keyOfPageObject: (PVPage *)p;
- (NSBitmapImageRep *) thumbnailOfPageObject: (PVPage *)p;

/* The page at dpi, turned. */
- (NSBitmapImageRep *) renderPage: (int)page dpi: (double)dpi;
/* A small picture of the page, turned, for the sidebar. */
- (NSBitmapImageRep *) thumbnailOfPage: (int)page;
- (BOOL) hasThumbnailOfPage: (int)page;

- (PVPageText *) textOfPage: (int)page;
/* Every match for query, page by page. */
- (NSArray *) search: (NSString *)query;

/* Between unturned page points and turned ones. */
- (NSRect) turnRect: (NSRect)r onPage: (int)page;
- (NSPoint) unturnPoint: (NSPoint)p onPage: (int)page;

/* Info: Title, Author, Producer, Creator, Subject. */
- (NSString *) infoForKey: (NSString *)key;
- (NSDate *) creationDate;
- (NSDate *) modificationDate;
@end

/* "Letter · 8.5 × 11 in", "A4 · 210 × 297 mm". */
NSString *PVPaperDescription (NSSize points);

#endif
