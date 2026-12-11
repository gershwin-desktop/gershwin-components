/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * File > Print… (nextbsd/nextbsd#729): a view that the print operation
 * pages through, one sheet per PDF page or one for the picture, each
 * scaled to fit the printable area and centred. The print panel's page
 * range (From/To) picks PDF pages, since the view knows its page count.
 */

#import <AppKit/AppKit.h>

@class PVPDFDocument;

@interface PVPrint : NSObject

/* Print the PDF's pages, or the picture turned `quarters` clockwise,
   from `window` (the print panel runs as its sheet or modal panel). */
+ (void) printPDF: (PVPDFDocument *)pdf
           bitmap: (NSBitmapImageRep *)bitmap
         quarters: (int)quarters
             name: (NSString *)name
           window: (NSWindow *)window;

@end
