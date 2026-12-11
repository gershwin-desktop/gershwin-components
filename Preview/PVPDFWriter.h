/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPDFWriter: writes a new PDF file from a list of pages (PVPageList.h),
 * which may come from several files. Each page is copied with everything
 * it uses (contents, resources, fonts, annotations) and nothing else, its
 * inherited attributes made its own, its /Rotate set as turned. The
 * catalog's document-wide parts (outline, names, form, metadata, viewer
 * settings) come from the main file. Foundation only.
 *
 * What refers to a page that isn't kept (a link, an outline entry)
 * becomes null, and a page's resources keep only what its content uses,
 * so the new file doesn't drag the dropped pages along.
 *
 * Uncompressed streams are deflated. A file of PDF 1.5 or later packs its
 * other objects into object streams with a cross-reference stream; an
 * older one keeps a classic cross-reference table.
 */

#ifndef _PV_PDF_WRITER_H_
#define _PV_PDF_WRITER_H_

#import <Foundation/Foundation.h>

@class PVPDFFile;

@interface PVPDFWriter : NSObject

/* nil, with *error, when a page's file is encrypted or unreadable.
   primary: whose catalog and document info the new file keeps (nil: the
   first page's file). */
+ (NSData *) dataWithPages: (NSArray *)pages
                   primary: (PVPDFFile *)primary
                     error: (NSError **)error;

/* Why a page from this file can't be written, nil when it can. */
+ (NSString *) reasonFileCannotBeWritten: (PVPDFFile *)file;

/* An object as PDF syntax, for tests and for writers of new objects. */
+ (NSData *) serialize: (id)object;
@end

#endif
