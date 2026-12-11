/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPDFDocument.h"
#import "PVImage.h"
#import "PVPDFFile.h"
#import "PVPDFWriter.h"
#import "PVPageList.h"

/* How many rendered pages are kept, and the thumbnails' width. */
#define PVKeptRenders 10
#define PVThumbWidth 84.0

@implementation PVMatch
@end

@implementation PVPageText

- (void) dealloc
{
  PVTextFree (&text);
  [super dealloc];
}

- (int) glyphNearest: (NSPoint)p
{
  double best = 1e30;
  int i, found = -1;

  for (i = 0; i < text.count; i++)
    {
      PVRect r = text.rects[i];
      double dx = 0, dy = 0, d;

      if (p.x < r.x)
        dx = r.x - p.x;
      else if (p.x > r.x + r.w)
        dx = p.x - (r.x + r.w);
      if (p.y < r.y)
        dy = r.y - p.y;
      else if (p.y > r.y + r.h)
        dy = p.y - (r.y + r.h);
      /* Lines first: being on the line matters more than how far along. */
      d = dx + 4 * dy;
      if (d < best)
        {
          best = d;
          found = i;
          if (d == 0)
            break;
        }
    }
  return found;
}

- (NSString *) stringFrom: (int)from to: (int)to
{
  NSMutableString *s = [NSMutableString string];
  int i;

  if (from > to)
    {
      i = from;
      from = to;
      to = i;
    }
  if (from < 0)
    from = 0;
  if (to >= text.count)
    to = text.count - 1;
  for (i = from; i <= to; i++)
    {
      unichar c = text.chars[i];

      [s appendString: [NSString stringWithCharacters: &c length: 1]];
      if (i < to)
        {
          if (text.flags[i] & PVGlyphLine)
            [s appendString: @"\n"];
          else if (text.flags[i] & PVGlyphSpace)
            [s appendString: @" "];
        }
    }
  return s;
}

@end

/* Poppler's side of a PVPDFFile, hung on it as its renderer: the open
   document and its pages' sizes. The serial number, unlike an address,
   is never reused, so caches can be keyed by it. */
@interface PVRenderer : NSObject
{
@public
  PVPDF *pdf;
  NSData *data;
  unsigned long serial;
  int count;
  NSSize *sizes;
}
@end

@implementation PVRenderer

- (void) dealloc
{
  PVPDFClose (pdf);
  free (sizes);
  RELEASE (data);
  [super dealloc];
}

@end

NSString *const PVPDFDocumentPagesChangedNotification =
  @"PVPDFDocumentPagesChanged";

/* Opens file's bytes with Poppler and hangs the result on it. NO when
   Poppler can't open them (*locked: because of a password). */
static BOOL
PVAttachRenderer (PVPDFFile *file, NSString *password, BOOL *locked)
{
  static unsigned long serials;
  NSData *data = [file data];
  int isLocked = 0, i;
  PVRenderer *r;
  PVPDF *pdf;

  if ([file renderer] != nil)
    return YES;
  pdf = PVPDFOpenData ([data bytes], (long) [data length],
                       [password UTF8String], &isLocked);
  if (locked != NULL)
    *locked = isLocked != 0;
  if (pdf == NULL)
    return NO;
  if (PVPDFPageCount (pdf) <= 0)
    {
      PVPDFClose (pdf);
      return NO;
    }
  r = AUTORELEASE ([[PVRenderer alloc] init]);
  r->pdf = pdf;
  r->data = RETAIN (data);
  r->serial = ++serials;
  r->count = PVPDFPageCount (pdf);
  r->sizes = calloc (r->count, sizeof (NSSize));
  for (i = 0; i < r->count; i++)
    {
      double w, h;

      PVPDFPageSize (pdf, i, &w, &h);
      r->sizes[i] = NSMakeSize (w, h);
    }
  [file setRenderer: r];
  return YES;
}

static PVRenderer *
PVRendererOf (PVPage *p)
{
  return (PVRenderer *) [[p file] renderer];
}

@implementation PVPDFDocument

+ (PVPDFDocument *) documentWithPath: (NSString *)p locked: (BOOL *)locked
{
  return [self documentWithPath: p password: nil locked: locked];
}

+ (PVPDFDocument *) documentWithPath: (NSString *)p
                            password: (NSString *)password
                              locked: (BOOL *)locked
{
  PVPDFFile *file = [PVPDFFile fileWithContentsOfFile: p];
  PVPDFDocument *d;

  if (locked != NULL)
    *locked = NO;
  if ([[file data] length] == 0
      || !PVAttachRenderer (file, password, locked))
    return nil;
  d = AUTORELEASE ([[PVPDFDocument alloc] init]);
  d->path = [p copy];
  d->primary = RETAIN (file);
  d->pages = RETAIN ([PVPageList pagesOfFile: file
                                       count: ((PVRenderer *)
                                               [file renderer])->count]);
  d->renders = [[NSMutableDictionary alloc] init];
  d->renderOrder = [[NSMutableArray alloc] init];
  d->thumbs = [[NSMutableDictionary alloc] init];
  d->texts = [[NSMutableDictionary alloc] init];
  return d;
}

+ (NSArray *) pagesOfPDFData: (NSData *)data
{
  PVPDFFile *file;

  if ([data length] == 0)
    return nil;
  file = [PVPDFFile fileWithData: data];
  if (!PVAttachRenderer (file, nil, NULL))
    return nil;
  return [PVPageList pagesOfFile: file
                           count: ((PVRenderer *) [file renderer])->count];
}

+ (NSArray *) pagesOfPDFAtPath: (NSString *)p locked: (BOOL *)locked
{
  PVPDFFile *file = [PVPDFFile fileWithContentsOfFile: p];

  if (locked != NULL)
    *locked = NO;
  if ([[file data] length] == 0 || !PVAttachRenderer (file, nil, locked))
    return nil;
  return [PVPageList pagesOfFile: file
                           count: ((PVRenderer *) [file renderer])->count];
}

- (void) dealloc
{
  RELEASE (path);
  RELEASE (primary);
  RELEASE (pages);
  RELEASE (renders);
  RELEASE (renderOrder);
  RELEASE (thumbs);
  RELEASE (texts);
  [super dealloc];
}

- (NSString *) path
{
  return path;
}

- (PVPDFFile *) primaryFile
{
  return primary;
}

- (int) pageCount
{
  return (int) [pages count];
}

- (NSArray *) pages
{
  return pages;
}

- (void) setPages: (NSArray *)newPages
{
  if (newPages == pages)
    return;
  ASSIGN (pages, [NSArray arrayWithArray: newPages]);
  /* Renders and thumbnails are keyed by what the page looks like, so
     they stay right; only the order is new. */
  [[NSNotificationCenter defaultCenter]
    postNotificationName: PVPDFDocumentPagesChangedNotification object: self];
}

- (PVPage *) page: (int)i
{
  if (i < 0 || i >= (int) [pages count])
    return nil;
  return [pages objectAtIndex: i];
}

- (NSString *) whyPagesCannotBeEdited: (NSArray *)somePages
{
  NSUInteger i;

  for (i = 0; i < [somePages count]; i++)
    {
      PVPage *p = [somePages objectAtIndex: i];
      NSString *why = [PVPDFWriter reasonFileCannotBeWritten: [p file]];

      if (why != nil)
        return why;
      /* Poppler and the structure reader must agree on the pages, or an
         edit would move other pages than the ones shown. */
      if ((int) [[p file] pageCount] != PVRendererOf (p)->count)
        return @"The PDF's pages couldn't be read reliably, so they can't "
               @"be changed or copied.";
    }
  return nil;
}

- (NSData *) PDFDataWithPages: (NSArray *)somePages error: (NSError **)error
{
  NSString *why = [self whyPagesCannotBeEdited: somePages];

  if (why != nil)
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: PVPDFErrorDomain code: 3
                                 userInfo: [NSDictionary
                                             dictionaryWithObject: why
                                                           forKey:
                                               NSLocalizedDescriptionKey]];
      return nil;
    }
  return [PVPDFWriter dataWithPages: somePages primary: primary error: error];
}

- (BOOL) saveToPath: (NSString *)newPath error: (NSError **)error
{
  NSData *data = [self PDFDataWithPages: pages error: error];
  PVPDFFile *file;
  NSMutableArray *now;
  NSUInteger i;

  if (data == nil)
    return NO;
  if (![data writeToFile: newPath atomically: YES])
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: PVPDFErrorDomain code: 4
                                 userInfo: [NSDictionary
                                             dictionaryWithObject:
                                               @"The file couldn't be "
                                               @"written: you may not have "
                                               @"permission to change it."
                                                           forKey:
                                               NSLocalizedDescriptionKey]];
      return NO;
    }
  /* Go on with the file as written, so the next save starts from it;
     the old files stay open for undo. */
  file = [PVPDFFile fileWithData: data];
  [file setPath: newPath];
  if (!PVAttachRenderer (file, nil, NULL)
      || ((PVRenderer *) [file renderer])->count != (int) [pages count])
    return YES;
  now = [NSMutableArray array];
  for (i = 0; i < [pages count]; i++)
    {
      PVPage *p = [PVPage pageWithFile: file index: i quarters: 0];
      NSString *oldKey = [self keyOfPage: (int) i];
      id thumb = [thumbs objectForKey: oldKey];

      [now addObject: p];
      /* The page looks the same: keep its thumbnail. Its text stays
         behind, since a turn is now the file's own. */
      if (thumb != nil)
        [thumbs setObject: thumb
                   forKey: [NSString stringWithFormat: @"%lu:%lu:0",
                                     ((PVRenderer *) [file renderer])->serial,
                                     (unsigned long) i]];
    }
  ASSIGN (primary, file);
  ASSIGN (path, newPath);
  [self setPages: now];
  return YES;
}

- (int) quartersOfPage: (int)page
{
  return [[self page: page] quarters];
}

- (NSString *) keyOfPageObject: (PVPage *)p
{
  if (p == nil)
    return @"";
  return [NSString stringWithFormat: @"%lu:%lu:%d", PVRendererOf (p)->serial,
                   (unsigned long) [p index], [p quarters]];
}

- (NSString *) keyOfPage: (int)page
{
  return [self keyOfPageObject: [self page: page]];
}

/* The page's text is the same however it is turned. */
- (NSString *) textKeyOfPage: (int)page
{
  PVPage *p = [self page: page];

  return [NSString stringWithFormat: @"%lu:%lu", PVRendererOf (p)->serial,
                   (unsigned long) [p index]];
}

- (NSSize) unturnedSizeOfPage: (int)page
{
  PVPage *p = [self page: page];
  PVRenderer *r;

  if (p == nil)
    return NSMakeSize (612, 792);
  r = PVRendererOf (p);
  if ((int) [p index] >= r->count)
    return NSMakeSize (612, 792);
  return r->sizes[[p index]];
}

- (NSSize) sizeOfPage: (int)page
{
  NSSize s = [self unturnedSizeOfPage: page];

  return ([self quartersOfPage: page] % 2)
    ? NSMakeSize (s.height, s.width) : s;
}

- (NSBitmapImageRep *) render: (int)page dpi: (double)dpi
{
  PVPage *p = [self page: page];
  unsigned char *rgb;
  int w, h, stride;
  NSBitmapImageRep *rep;
  NSSize s = [self sizeOfPage: page];

  if (p == nil)
    return nil;
  rgb = PVPDFRender (PVRendererOf (p)->pdf, (int) [p index], dpi,
                     [p quarters], &w, &h, &stride);
  if (rgb == NULL)
    return nil;
  rep = [PVImage bitmapWithRGB: rgb width: w height: h stride: stride];
  free (rgb);
  [rep setSize: s];
  return rep;
}

- (NSBitmapImageRep *) renderPage: (int)page dpi: (double)dpi
{
  NSString *key;
  NSBitmapImageRep *rep;

  if (page < 0 || page >= [self pageCount])
    return nil;
  key = [NSString stringWithFormat: @"%@ %.1f", [self keyOfPage: page], dpi];
  rep = [renders objectForKey: key];
  if (rep != nil)
    {
      [renderOrder removeObject: key];
      [renderOrder addObject: key];
      return rep;
    }
  rep = [self render: page dpi: dpi];
  if (rep == nil)
    return nil;
  [renders setObject: rep forKey: key];
  [renderOrder addObject: key];
  while ([renderOrder count] > PVKeptRenders)
    {
      [renders removeObjectForKey: [renderOrder objectAtIndex: 0]];
      [renderOrder removeObjectAtIndex: 0];
    }
  return rep;
}

- (BOOL) hasThumbnailOfPage: (int)page
{
  return [thumbs objectForKey: [self keyOfPage: page]] != nil;
}

- (NSBitmapImageRep *) thumbnailOfPageObject: (PVPage *)p
{
  NSString *key = [self keyOfPageObject: p];
  NSBitmapImageRep *rep = [thumbs objectForKey: key];
  PVRenderer *r;
  unsigned char *rgb;
  int w, h, stride;
  NSSize s;

  if (rep != nil || p == nil)
    return rep;
  r = PVRendererOf (p);
  if ((int) [p index] >= r->count)
    return nil;
  s = r->sizes[[p index]];
  if ([p quarters] % 2)
    s = NSMakeSize (s.height, s.width);
  /* Twice the size it is drawn, for a sharp thumbnail. */
  rgb = PVPDFRender (r->pdf, (int) [p index],
                     72.0 * 2 * PVThumbWidth / MAX (s.width, 1),
                     [p quarters], &w, &h, &stride);
  if (rgb == NULL)
    return nil;
  rep = [PVImage bitmapWithRGB: rgb width: w height: h stride: stride];
  free (rgb);
  [rep setSize: s];
  [thumbs setObject: rep forKey: key];
  return rep;
}

- (NSBitmapImageRep *) thumbnailOfPage: (int)page
{
  return [self thumbnailOfPageObject: [self page: page]];
}

- (PVPageText *) textOfPage: (int)page
{
  NSString *key;
  PVPageText *t;
  PVPage *p = [self page: page];

  if (p == nil)
    return nil;
  key = [self textKeyOfPage: page];
  t = [texts objectForKey: key];
  if (t != nil)
    return t;
  t = AUTORELEASE ([[PVPageText alloc] init]);
  PVPDFText (PVRendererOf (p)->pdf, (int) [p index], &t->text);
  [texts setObject: t forKey: key];
  return t;
}

- (NSArray *) search: (NSString *)query
{
  NSMutableArray *found = [NSMutableArray array];
  const char *q = [query UTF8String];
  int page, i, n, count = [self pageCount];

  if ([query length] == 0)
    return found;
  for (page = 0; page < count; page++)
    {
      PVPage *p = [self page: page];
      PVRect *rects = NULL;

      n = PVPDFSearch (PVRendererOf (p)->pdf, (int) [p index], q, &rects);
      for (i = 0; i < n; i++)
        {
          PVMatch *m = AUTORELEASE ([[PVMatch alloc] init]);

          m->page = page;
          m->rect = NSMakeRect (rects[i].x, rects[i].y, rects[i].w,
                                rects[i].h);
          [found addObject: m];
        }
      free (rects);
    }
  return found;
}

- (NSPoint) turnPoint: (NSPoint)p size: (NSSize)s quarters: (int)q
{
  switch (q)
    {
    case 1: return NSMakePoint (s.height - p.y, p.x);
    case 2: return NSMakePoint (s.width - p.x, s.height - p.y);
    case 3: return NSMakePoint (p.y, s.width - p.x);
    default: return p;
    }
}

- (NSRect) turnRect: (NSRect)r onPage: (int)page
{
  NSSize s = [self unturnedSizeOfPage: page];
  int q = [self quartersOfPage: page];
  NSPoint a = [self turnPoint: r.origin size: s quarters: q];
  NSPoint b = [self turnPoint: NSMakePoint (NSMaxX (r), NSMaxY (r)) size: s
                     quarters: q];

  return NSMakeRect (MIN (a.x, b.x), MIN (a.y, b.y), fabs (a.x - b.x),
                     fabs (a.y - b.y));
}

- (NSPoint) unturnPoint: (NSPoint)p onPage: (int)page
{
  NSSize s = [self unturnedSizeOfPage: page];

  switch ([self quartersOfPage: page])
    {
    case 1: return NSMakePoint (p.y, s.height - p.x);
    case 2: return NSMakePoint (s.width - p.x, s.height - p.y);
    case 3: return NSMakePoint (s.width - p.y, p.x);
    default: return p;
    }
}

- (PVPDF *) primaryPDF
{
  return ((PVRenderer *) [primary renderer])->pdf;
}

- (NSString *) infoForKey: (NSString *)key
{
  char *v = PVPDFInfo ([self primaryPDF], [key UTF8String]);
  NSString *s;

  if (v == NULL)
    return nil;
  s = [NSString stringWithUTF8String: v];
  free (v);
  s = [s stringByTrimmingCharactersInSet:
           [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [s length] > 0 ? s : nil;
}

- (NSDate *) creationDate
{
  time_t t = PVPDFDate ([self primaryPDF], "CreationDate");

  return t > 0 ? [NSDate dateWithTimeIntervalSince1970: t] : nil;
}

- (NSDate *) modificationDate
{
  time_t t = PVPDFDate ([self primaryPDF], "ModDate");

  return t > 0 ? [NSDate dateWithTimeIntervalSince1970: t] : nil;
}

@end

NSString *
PVPaperDescription (NSSize p)
{
  static const struct
  {
    const char *name;
    double w, h;		/* points */
    BOOL metric;
  } papers[] = {
    { "Letter", 612, 792, NO }, { "Legal", 612, 1008, NO },
    { "Tabloid", 792, 1224, NO }, { "A3", 841.9, 1190.6, YES },
    { "A4", 595.3, 841.9, YES }, { "A5", 419.5, 595.3, YES },
    { "B5", 498.9, 708.7, YES }
  };
  double w = MIN (p.width, p.height), h = MAX (p.width, p.height);
  unsigned i;

  for (i = 0; i < sizeof (papers) / sizeof (papers[0]); i++)
    if (fabs (papers[i].w - w) < 3 && fabs (papers[i].h - h) < 3)
      {
        NSString *name = [NSString stringWithUTF8String: papers[i].name];
        double a = p.width, b = p.height;

        if (papers[i].metric)
          return [NSString stringWithFormat: @"%@ · %.0f × %.0f mm", name,
                           a / 72 * 25.4, b / 72 * 25.4];
        return [NSString stringWithFormat: @"%@ · %g × %g in", name,
                         round (a / 72 * 100) / 100,
                         round (b / 72 * 100) / 100];
      }
  return [NSString stringWithFormat: @"%g × %g in",
                   round (p.width / 72 * 100) / 100,
                   round (p.height / 72 * 100) / 100];
}
