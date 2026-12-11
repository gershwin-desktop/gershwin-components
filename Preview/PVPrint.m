/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPrint.h"
#import "PVPDFDocument.h"
#import <GNUstepBase/GNUstep.h>

/* PDF pages are drawn at this resolution for the printer. */
static const double PVPrintDPI = 300.0;

@interface PVPrintView : NSView
{
  PVPDFDocument *pdf;
  NSBitmapImageRep *bitmap;
  int quarters;
  NSSize sheet;		/* the printable area, in points */
  int count;
}
- (id) initWithPDF: (PVPDFDocument *)p bitmap: (NSBitmapImageRep *)b
          quarters: (int)q sheet: (NSSize)s;
@end

@implementation PVPrintView

- (id) initWithPDF: (PVPDFDocument *)p bitmap: (NSBitmapImageRep *)b
          quarters: (int)q sheet: (NSSize)s
{
  int n = p != nil ? [p pageCount] : 1;

  self = [super initWithFrame: NSMakeRect (0, 0, s.width, s.height * n)];
  if (self != nil)
    {
      pdf = RETAIN (p);
      bitmap = RETAIN (b);
      quarters = ((q % 4) + 4) % 4;
      sheet = s;
      count = n;
    }
  return self;
}

- (void) dealloc
{
  RELEASE (pdf);
  RELEASE (bitmap);
  [super dealloc];
}

/* Not flipped: a bitmap drawn in a flipped view comes out upside down.
   Page 1 is the top sheet, so page p's sheet is (count - p) sheets up
   from the bottom. */
- (BOOL) knowsPageRange: (NSRangePointer)range
{
  *range = NSMakeRange (1, count);
  return YES;
}

- (NSRect) rectForPage: (NSInteger)page
{
  return NSMakeRect (0, (count - page) * sheet.height, sheet.width,
                     sheet.height);
}

/* `size` scaled to fit the sheet, centred in the sheet whose bottom
   edge is at `bottom`. */
- (NSRect) fit: (NSSize)size bottom: (double)bottom
{
  double s = MIN (sheet.width / size.width, sheet.height / size.height);
  NSSize d = NSMakeSize (size.width * s, size.height * s);

  return NSMakeRect ((sheet.width - d.width) / 2,
                     bottom + (sheet.height - d.height) / 2, d.width, d.height);
}

- (void) drawRect: (NSRect)r
{
  /* Sheets from the bottom: sheet k holds page index count - 1 - k. */
  int low = (int) floor (NSMinY (r) / sheet.height);
  int high = (int) ceil (NSMaxY (r) / sheet.height) - 1;
  int k;

  for (k = MAX (low, 0); k <= high && k < count; k++)
    {
      int i = count - 1 - k;
      double bottom = k * sheet.height;

      if (pdf != nil)
        {
          NSSize pt = [pdf sizeOfPage: i];
          NSBitmapImageRep *rep = [pdf renderPage: i dpi: PVPrintDPI];

          if (rep != nil && pt.width > 0 && pt.height > 0)
            [rep drawInRect: [self fit: pt bottom: bottom]];
        }
      else if (bitmap != nil)
        {
          NSSize px = NSMakeSize ([bitmap pixelsWide], [bitmap pixelsHigh]);
          NSSize shown = (quarters % 2) ? NSMakeSize (px.height, px.width) : px;
          NSRect box = [self fit: shown bottom: bottom];
          NSAffineTransform *t = [NSAffineTransform transform];
          NSRect drawn;

          if (shown.width <= 0 || shown.height <= 0)
            continue;
          /* Turn about the box's centre, then draw the picture unturned
             in a box of its own proportions. */
          [NSGraphicsContext saveGraphicsState];
          [t translateXBy: NSMidX (box) yBy: NSMidY (box)];
          /* clockwise quarters; positive degrees turn anticlockwise */
          [t rotateByDegrees: -90.0 * quarters];
          [t concat];
          drawn = (quarters % 2)
            ? NSMakeRect (-NSHeight (box) / 2, -NSWidth (box) / 2,
                          NSHeight (box), NSWidth (box))
            : NSMakeRect (-NSWidth (box) / 2, -NSHeight (box) / 2,
                          NSWidth (box), NSHeight (box));
          [bitmap drawInRect: drawn];
          [NSGraphicsContext restoreGraphicsState];
        }
    }
}

@end

@implementation PVPrint

+ (void) printPDF: (PVPDFDocument *)pdf
           bitmap: (NSBitmapImageRep *)bitmap
         quarters: (int)quarters
             name: (NSString *)name
           window: (NSWindow *)window
{
  NSPrintInfo *info = AUTORELEASE ([[NSPrintInfo sharedPrintInfo] copy]);
  NSSize paper, sheet, first;
  PVPrintView *view;
  NSPrintOperation *op;

  if (pdf == nil && bitmap == nil)
    {
      NSBeep ();
      return;
    }
  /* Landscape when the first page (or the turned picture) is wider. */
  if (pdf != nil)
    first = [pdf sizeOfPage: 0];
  else
    first = (quarters % 2)
      ? NSMakeSize ([bitmap pixelsHigh], [bitmap pixelsWide])
      : NSMakeSize ([bitmap pixelsWide], [bitmap pixelsHigh]);
  [info setOrientation: first.width > first.height
    ? NSLandscapeOrientation : NSPortraitOrientation];
  [info setHorizontalPagination: NSClipPagination];
  [info setVerticalPagination: NSClipPagination];
  [info setHorizontallyCentered: YES];
  [info setVerticallyCentered: YES];
  paper = [info paperSize];
  if ([info orientation] == NSLandscapeOrientation && paper.height > paper.width)
    paper = NSMakeSize (paper.height, paper.width);
  sheet = NSMakeSize (paper.width - [info leftMargin] - [info rightMargin],
                      paper.height - [info topMargin] - [info bottomMargin]);
  view = AUTORELEASE ([[PVPrintView alloc] initWithPDF: pdf bitmap: bitmap
                                              quarters: quarters
                                                 sheet: sheet]);
  op = [NSPrintOperation printOperationWithView: view printInfo: info];
  [op setShowsPrintPanel: YES];
  [op runOperationModalForWindow: window delegate: nil
                  didRunSelector: NULL contextInfo: NULL];
}

@end
