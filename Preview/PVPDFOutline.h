/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPDFOutline: a PDF's table of contents (its outline, /Outlines in the
 * catalog), with the page each entry goes to. Poppler's C++ interface
 * gives the titles but not where they lead, so Preview reads the outline
 * from the file's structure itself. Foundation only.
 */

#ifndef _PV_PDF_OUTLINE_H_
#define _PV_PDF_OUTLINE_H_

#import <Foundation/Foundation.h>

@class PVPDFFile;

@interface PVPDFOutlineItem : NSObject
@property (nonatomic, readonly, copy) NSString *title;
/* Object number of the page the entry goes to; 0 when it leads nowhere
   in this file (a web link, another file, a page that isn't there). */
@property (nonatomic, readonly) NSUInteger pageObject;
@property (nonatomic, readonly, copy) NSArray *children;
/* The file asks for the entry's children to be shown at first. */
@property (nonatomic, readonly) BOOL open;

/* The top entries of the file's outline; empty when it has none, or
   when it is encrypted, since its titles are then encrypted too. */
+ (NSArray *) outlineOfFile: (PVPDFFile *)file;
@end

#endif
