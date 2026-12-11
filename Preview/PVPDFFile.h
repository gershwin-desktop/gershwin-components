/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPDFFile: the structure of a PDF file, as page editing needs it: the
 * cross-reference sections (tables and streams, with every update the
 * file has had), the objects (also those in object streams), the
 * trailer, the catalog and the pages in order with the attributes they
 * inherit. Rendering is Poppler's job; this reads only what a writer
 * needs to put the pages into a new file. Foundation and zlib only.
 *
 * A file whose cross-reference is damaged is read by scanning it for its
 * objects, as PDF readers do.
 */

#ifndef _PV_PDF_FILE_H_
#define _PV_PDF_FILE_H_

#import <Foundation/Foundation.h>
#import "PVPDFObjects.h"
#import "PVPDFParser.h"

extern NSString *const PVPDFErrorDomain;

/* A page of the file. */
@interface PVPDFPageInfo : NSObject
@property (nonatomic, readonly) PVPDFRef *ref;
@property (nonatomic, readonly, copy) NSDictionary *dictionary;
/* What the page has from itself or from the page tree above it. nil
   when neither has it. */
@property (nonatomic, readonly) id resources;
@property (nonatomic, readonly) id mediaBox;
@property (nonatomic, readonly) id cropBox;
/* /Rotate in degrees, 0, 90, 180 or 270. */
@property (nonatomic, readonly) int rotation;
@end

@interface PVPDFFile : NSObject <PVPDFLengthResolver>
/* The file's structure. Never nil: when the bytes aren't a PDF this can
   read, error says why and there are no pages. */
+ (PVPDFFile *) fileWithData: (NSData *)data;
+ (PVPDFFile *) fileWithContentsOfFile: (NSString *)path;

@property (nonatomic, readonly) NSData *data;
/* nil when the structure was read. */
@property (nonatomic, readonly) NSError *error;
/* "1.4" from the header, or the catalog's /Version when that is later. */
@property (nonatomic, readonly, copy) NSString *version;
@property (nonatomic, readonly, copy) NSDictionary *trailer;
@property (nonatomic, readonly, copy) NSDictionary *catalog;
/* The file has an /Encrypt dictionary: its strings and streams can't be
   copied into another file as they are. */
@property (nonatomic, readonly) BOOL encrypted;
/* The cross-reference was damaged and the objects were found by
   scanning the file. */
@property (nonatomic, readonly) BOOL repaired;
@property (nonatomic, readonly, copy) NSArray *pages;	/* PVPDFPageInfo */
/* Object numbers of the pages and of the page tree's inner nodes. */
@property (nonatomic, readonly, copy) NSSet *pageObjectNumbers;
@property (nonatomic, readonly, copy) NSSet *pageTreeNodeNumbers;
/* For whoever shows the file: Preview hangs its Poppler document here,
   so it lives exactly as long as pages of this file are anywhere. */
@property (nonatomic, strong) id renderer;
/* Where the file came from, when it was a file. */
@property (nonatomic, copy) NSString *path;

- (NSUInteger) pageCount;
/* The object, nil when there is none; null comes back as nil too. */
- (id) objectForNumber: (NSUInteger)number;
/* A reference's object; anything else as it is. */
- (id) resolve: (id)object;
/* Highest object number plus one. */
- (NSUInteger) objectCount;
@end

#endif
