/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPDFObjects: the values a PDF file is made of, as Preview's own PDF
 * reader and writer (PVPDFFile, PVPDFWriter) handle them. Foundation only,
 * so the page editing can be tested without a display.
 *
 * Integers and reals are NSNumbers (reals made with numberWithDouble:),
 * arrays NSArrays, dictionaries NSDictionaries keyed by the name without
 * its slash. Names, strings, references, streams and the keywords true,
 * false and null have their own classes, because a writer must tell them
 * apart from each other and from numbers.
 */

#ifndef _PV_PDF_OBJECTS_H_
#define _PV_PDF_OBJECTS_H_

#import <Foundation/Foundation.h>

/* /Name. The bytes after the slash, #xx escapes undone, as Latin-1 so
   that any byte survives the round trip. */
@interface PVPDFName : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSString *string;
+ (instancetype) nameWithString: (NSString *)string;
@end

/* (A string) or <hex>: bytes. */
@interface PVPDFString : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSData *data;
+ (instancetype) stringWithData: (NSData *)data;
+ (instancetype) stringWithText: (NSString *)text;
/* The bytes as text: UTF-16BE or UTF-8 with a byte order mark, else
   PDFDocEncoding. */
- (NSString *) text;
@end

/* 12 0 R */
@interface PVPDFRef : NSObject <NSCopying>
@property (nonatomic, readonly) NSUInteger number;
@property (nonatomic, readonly) NSUInteger generation;
+ (instancetype) refWithNumber: (NSUInteger)number
                    generation: (NSUInteger)generation;
@end

/* A stream: its dictionary and its bytes as they are in the file. */
@interface PVPDFStream : NSObject
@property (nonatomic, readonly, copy) NSDictionary *dictionary;
@property (nonatomic, readonly, copy) NSData *rawData;
+ (instancetype) streamWithDictionary: (NSDictionary *)dictionary
                              rawData: (NSData *)data;
/* The bytes with the stream's filters undone: FlateDecode, with or
   without a PNG or TIFF predictor. nil for any other filter, since only
   cross-reference and object streams need decoding here. */
- (NSData *) decodedData;
@end

/* true, false and null: one instance each. */
@interface PVPDFKeyword : NSObject
@property (nonatomic, readonly, copy) NSString *word;
+ (PVPDFKeyword *) trueValue;
+ (PVPDFKeyword *) falseValue;
+ (PVPDFKeyword *) nullValue;
@end

/* YES for an NSNumber made from a double or float, which a writer must
   write with a decimal point. */
BOOL PVPDFNumberIsReal (NSNumber *number);

/* The value under key when it is a name, else nil. */
NSString *PVPDFNameValue (id object);

/* zlib's deflate, for writers that compress what they make. */
NSData *PVPDFDeflate (NSData *data);
/* zlib's inflate; tolerant of a missing or damaged end, as files often
   are. nil when nothing could be inflated. */
NSData *PVPDFInflate (NSData *data);

#endif
