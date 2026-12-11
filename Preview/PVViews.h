/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Preview's own views: the toolbar, the sidebar of pictures or pages,
 * the status bar, and what shows the picture or the PDF's pages.
 */

#ifndef _PV_VIEWS_H_
#define _PV_VIEWS_H_

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

/* The toolbar strip: a text-field-high row of controls and its margins. */
#define PVToolbarHeight (METRICS_TEXT_INPUT_FIELD_HEIGHT \
                         + 2 * METRICS_TOOLBAR_VERTICAL_MARGIN)

@class PVPDFDocument;
@class PVMatch;

typedef enum
{
  PVToolSidebar,
  PVToolZoomOut,
  PVToolZoomIn,
  PVToolRotate,
  PVToolInfo,
  PVToolSlides,
  PVToolShare,
  PVToolPreviousMatch,
  PVToolNextMatch,
  PVToolCount
} PVTool;

/* What the views tell the window's PVViewer. */
@protocol PVViewsOwner
- (void) toolClicked: (PVTool)tool;
- (NSUInteger) sidebarCount;
- (NSImage *) sidebarThumbnail: (NSUInteger)index;	/* nil: not yet */
- (NSSize) sidebarThumbnailSize: (NSUInteger)index;
- (NSString *) sidebarLabel: (NSUInteger)index;
- (void) sidebarChose: (NSUInteger)index;
/* Keys the picture or the pages don't use: arrows, Escape. */
- (BOOL) viewKeyDown: (NSEvent *)event;
- (void) pagesScrolled;
- (void) searchFor: (NSString *)text;
/* The thumbnails show a PDF's pages, which can be edited. */
- (BOOL) sidebarEditsPages;
/* Edit menu actions (cut:, copy:, paste:, delete:) and the context
   menu's, sent while the sidebar has the keyboard. */
- (void) sidebarPerform: (SEL)action;
- (BOOL) sidebarValidates: (SEL)action;
/* Dragging thumbnails: within the sidebar the chosen pages move; what
   is dropped from elsewhere (pages of another window, PDF files) is
   inserted before index. */
- (void) sidebarMovePages: (NSIndexSet *)indexes before: (NSUInteger)index;
- (NSData *) sidebarPDFDataOfPages: (NSIndexSet *)indexes;
- (BOOL) sidebarInsertPDFData: (NSData *)data before: (NSUInteger)index;
- (BOOL) sidebarInsertFiles: (NSArray *)paths before: (NSUInteger)index;
@end

/* ---- the toolbar -------------------------------------------------------- */

/* A strip of standard controls under the title bar: segmented controls,
   the zoom as text, and the search field at the right end. */
@interface PVToolbar : NSView
{
  __unsafe_unretained id<PVViewsOwner> owner;
  NSSegmentedControl *sidebarControl;
  NSSegmentedControl *zoomControl;
  NSTextField *zoomLabel;
  NSSegmentedControl *actionControl;
  NSTextField *matchLabel;
  NSSegmentedControl *matchControl;
  NSSearchField *search;
}
- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o;
- (NSSearchField *) searchField;
- (void) setZoomText: (NSString *)s;
- (void) setMatchText: (NSString *)s;
- (void) setSidebarOn: (BOOL)flag;
@end

/* ---- the sidebar -------------------------------------------------------- */

@interface PVSidebar : NSView
{
  __unsafe_unretained id<PVViewsOwner> owner;
  NSInteger selected;		/* the row shown, -1 for none */
  NSMutableIndexSet *selection;	/* every chosen row, with selected */
  NSInteger anchor;		/* where a Shift-click range starts */
  NSInteger dropIndex;		/* where a drag would insert, -1 none */
  NSIndexSet *dragged;		/* the pages being dragged from here */
  NSMutableArray *tops;		/* each row's top */
  CGFloat height;
}
- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o;
/* The rows changed: count, sizes, labels. */
- (void) reload;
- (NSInteger) selectedIndex;
/* Shows index as the current row. It stays one of several chosen when
   it is among them (paging through chosen pages keeps them chosen);
   otherwise it becomes the only one. */
- (void) setSelectedIndex: (NSInteger)index;
- (NSIndexSet *) selectedIndexes;
/* Chooses rows; the first becomes the current one. */
- (void) setSelectedIndexes: (NSIndexSet *)indexes;
/* Scrolls the current row into view, as after being shown again. */
- (void) revealSelected;
@end

/* ---- the status bar ----------------------------------------------------- */

@interface PVStatusBar : NSView
{
  NSArray *left;
  NSString *right;
}
- (void) setLeft: (NSArray *)strings right: (NSString *)string;
@end

/* ---- a picture ---------------------------------------------------------- */

@interface PVImageCanvas : NSView
{
  __unsafe_unretained id<PVViewsOwner> owner;
  NSImage *image;
  NSSize pixels;
  double zoom;
}
- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o;
- (void) setBitmap: (NSBitmapImageRep *)rep;
- (void) setZoom: (double)z;
/* The frame for the scroll view's visible size. */
- (void) fitToVisibleSize: (NSSize)size;
@end

/* ---- a PDF's pages ------------------------------------------------------ */

@interface PVPDFCanvas : NSView
{
  __unsafe_unretained id<PVViewsOwner> owner;
  PVPDFDocument *doc;
  double zoom;
  double scale;			/* device pixels a point */
  NSArray *matches;		/* PVMatch */
  NSInteger currentMatch;
  /* selection: glyphs on one page */
  int selPage, selFrom, selTo;
  BOOL twoPages;		/* pages side by side, in pairs */
  NSRect *places;		/* each page's rect, x from the middle */
  int placeCount;
  NSSize extent;		/* what the pages need, margins included */
}
- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o;
- (void) setDocument: (PVPDFDocument *)d;
- (void) setZoom: (double)z;
- (double) zoom;
- (void) setDeviceScale: (double)s;
- (void) fitToVisibleSize: (NSSize)size;
/* Pages one below the other, or side by side in pairs (1 and 2, 3 and
   4, ...), as a printed document lies open. */
- (void) setTwoPages: (BOOL)flag;
- (BOOL) twoPages;
/* The zoom at which the page, with the page beside it when there are
   two, fits size; in width only, or whole. */
- (double) zoomFitting: (NSSize)size page: (int)page widthOnly: (BOOL)w;
/* Where the page is in the view. */
- (NSRect) rectOfPage: (int)page;
/* The page in the middle of rect. */
- (int) pageAt: (NSRect)visible;
- (void) setMatches: (NSArray *)m current: (NSInteger)i;
- (void) revealMatch: (PVMatch *)match;
/* Scrolls the page's top to the top. */
- (void) revealPage: (int)page;
- (void) clearSelection;
- (NSString *) selectedText;
- (void) layout;
@end

#endif
