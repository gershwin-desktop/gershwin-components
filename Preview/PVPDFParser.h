/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPDFParser: reads PDF objects (PVPDFObjects.h) from a file's bytes,
 * from a given offset on. Foundation only.
 */

#ifndef _PV_PDF_PARSER_H_
#define _PV_PDF_PARSER_H_

#import <Foundation/Foundation.h>

/* A stream's /Length may be a reference to another object; whoever owns
   the parser looks it up. */
@protocol PVPDFLengthResolver
- (id) resolve: (id)object;
@end

@interface PVPDFParser : NSObject
@property (nonatomic) NSUInteger position;
@property (nonatomic, weak) id<PVPDFLengthResolver> resolver;

- (instancetype) initWithData: (NSData *)data;
- (NSData *) data;

/* The next object, or nil at the end or on a syntax error (position is
   then somewhere after where it started). A bare keyword other than true,
   false and null comes back as nil too; use -readKeyword: for those. */
- (id) parseObject;
/* "12 0 obj <object> endobj" at the position. */
- (id) parseIndirectObject: (NSUInteger *)number
                generation: (NSUInteger *)generation;

/* Skips white space and comments, then reads word if it is next (and
   only then moves past it). */
- (BOOL) readKeyword: (NSString *)word;
/* An unsigned integer next, after white space. */
- (BOOL) readInteger: (unsigned long long *)value;
- (void) skipWhiteSpace;
@end

/* PDF's white space and delimiters. */
BOOL PVPDFIsWhiteSpace (unsigned char c);
BOOL PVPDFIsDelimiter (unsigned char c);

#endif
