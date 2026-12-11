/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVContentsView: a PDF's table of contents in the sidebar, in place of
 * the thumbnails, drawn like them. Entries with children open and close
 * with the triangle; choosing an entry shows its page. The entry of the
 * section being read is marked as the pages scroll.
 */

#ifndef _PV_CONTENTS_H_
#define _PV_CONTENTS_H_

#import <AppKit/AppKit.h>

@class PVPDFOutlineItem;

@protocol PVContentsOwner
/* Where the entry's page is now in the document, -1 when it isn't
   there (deleted, or the entry leads nowhere). */
- (NSInteger) contentsPageOfItem: (PVPDFOutlineItem *)item;
- (void) contentsChose: (PVPDFOutlineItem *)item;
@end

@interface PVContentsView : NSView
- (id) initWithFrame: (NSRect)frame owner: (id<PVContentsOwner>)owner;
/* The top entries; the file's open ones start out open. */
- (void) setItems: (NSArray *)items;
/* The pages moved, or the view changed size. */
- (void) reload;
/* Marks the entry of the section page is in. */
- (void) setCurrentPage: (NSInteger)page;
@end

#endif
