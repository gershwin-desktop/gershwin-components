/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPDFWriter.h"
#import "PVPDFFile.h"
#import "PVPDFObjects.h"
#import "PVPageList.h"
#include <stdio.h>
#include <string.h>

/* The catalog entries that belong to the document rather than to its
   page tree, and that a new file of its pages keeps. Not kept: the
   structure tree and page labels, which count pages by position and would
   be wrong once pages move; article threads, whose beads are dropped. */
static NSString *const PVKeptCatalogKeys[] = {
  @"Outlines", @"Names", @"Dests", @"AcroForm", @"OCProperties",
  @"Metadata", @"ViewerPreferences", @"PageMode", @"PageLayout", @"Lang",
  @"OpenAction"
};

static void
PVAppend (NSMutableData *out, NSString *s)
{
  NSData *d = [s dataUsingEncoding: NSISOLatin1StringEncoding
              allowLossyConversion: YES];

  [out appendData: d];
}

static void
PVAppendC (NSMutableData *out, const char *s)
{
  [out appendBytes: s length: strlen (s)];
}

static void
PVSerialize (NSMutableData *out, id object)
{
  char buffer[64];

  if (object == nil || object == [NSNull null])
    {
      PVAppendC (out, "null");
    }
  else if ([object isKindOfClass: [NSNumber class]])
    {
      if (PVPDFNumberIsReal (object))
        {
          double v = [object doubleValue];
          size_t len;

          /* Plain decimal, never an exponent, which PDF doesn't have. */
          snprintf (buffer, sizeof (buffer), "%.6f", v);
          len = strlen (buffer);
          while (len > 0 && buffer[len - 1] == '0')
            {
              buffer[--len] = '\0';
            }
          if (len > 0 && buffer[len - 1] == '.')
            {
              buffer[--len] = '\0';
            }
          if (strcmp (buffer, "-0") == 0 || len == 0)
            {
              strcpy (buffer, "0");
            }
          PVAppendC (out, buffer);
        }
      else
        {
          snprintf (buffer, sizeof (buffer), "%lld", [object longLongValue]);
          PVAppendC (out, buffer);
        }
    }
  else if ([object isKindOfClass: [PVPDFName class]])
    {
      NSData *bytes = [[object string]
                        dataUsingEncoding: NSISOLatin1StringEncoding
                     allowLossyConversion: YES];
      const unsigned char *b = [bytes bytes];
      NSUInteger i;

      PVAppendC (out, "/");
      for (i = 0; i < [bytes length]; i++)
        {
          unsigned char c = b[i];

          if (c < 0x21 || c > 0x7e || c == '#' || PVPDFIsDelimiter (c))
            {
              snprintf (buffer, sizeof (buffer), "#%02X", c);
              PVAppendC (out, buffer);
            }
          else
            {
              [out appendBytes: &c length: 1];
            }
        }
    }
  else if ([object isKindOfClass: [PVPDFString class]])
    {
      NSData *bytes = [object data];
      const unsigned char *b = [bytes bytes];
      NSUInteger i, n = [bytes length];
      BOOL plain = YES;

      for (i = 0; i < n; i++)
        {
          if (b[i] < 0x20 || b[i] > 0x7e)
            {
              plain = NO;
              break;
            }
        }
      if (plain)
        {
          PVAppendC (out, "(");
          for (i = 0; i < n; i++)
            {
              if (b[i] == '(' || b[i] == ')' || b[i] == '\\')
                {
                  PVAppendC (out, "\\");
                }
              [out appendBytes: b + i length: 1];
            }
          PVAppendC (out, ")");
        }
      else
        {
          PVAppendC (out, "<");
          for (i = 0; i < n; i++)
            {
              snprintf (buffer, sizeof (buffer), "%02x", b[i]);
              PVAppendC (out, buffer);
            }
          PVAppendC (out, ">");
        }
    }
  else if ([object isKindOfClass: [PVPDFRef class]])
    {
      snprintf (buffer, sizeof (buffer), "%lu %lu R",
                (unsigned long) [object number],
                (unsigned long) [object generation]);
      PVAppendC (out, buffer);
    }
  else if ([object isKindOfClass: [NSArray class]])
    {
      BOOL first = YES;

      PVAppendC (out, "[");
      for (id item in object)
        {
          if (!first)
            {
              PVAppendC (out, " ");
            }
          first = NO;
          PVSerialize (out, item);
        }
      PVAppendC (out, "]");
    }
  else if ([object isKindOfClass: [NSDictionary class]])
    {
      /* Sorted, so that the same pages always make the same file. */
      NSArray *keys = [[object allKeys]
                        sortedArrayUsingSelector: @selector(compare:)];

      PVAppendC (out, "<<");
      for (NSString *key in keys)
        {
          PVSerialize (out, [PVPDFName nameWithString: key]);
          PVAppendC (out, " ");
          PVSerialize (out, object[key]);
          PVAppendC (out, "\n");
        }
      PVAppendC (out, ">>");
    }
  else if ([object isKindOfClass: [PVPDFStream class]])
    {
      NSMutableDictionary *d = [[object dictionary] mutableCopy];
      NSData *raw = [object rawData];

      d[@"Length"] = @([raw length]);
      PVSerialize (out, d);
      PVAppendC (out, "\nstream\n");
      [out appendData: raw];
      PVAppendC (out, "\nendstream");
    }
  else if ([object isKindOfClass: [PVPDFKeyword class]])
    {
      PVAppend (out, [object word]);
    }
  else
    {
      PVAppendC (out, "null");
    }
}

/* One file being written. */
@interface PVWriteJob : NSObject
{
@public
  NSMutableData *out;
  NSMutableData *offsets;	/* unsigned long long, by new number */
  NSUInteger next;
  NSMutableDictionary *maps;	/* file -> (old number -> new number) */
  NSMutableDictionary *firstPages;	/* file -> (old page -> new number) */
  NSMutableArray *queue;	/* [file, old number, new number] */
  NSUInteger pagesNumber;
}
@end

@implementation PVWriteJob

- (instancetype) init
{
  if ((self = [super init]) != nil)
    {
      out = [NSMutableData data];
      offsets = [NSMutableData data];
      maps = [NSMutableDictionary dictionary];
      firstPages = [NSMutableDictionary dictionary];
      queue = [NSMutableArray array];
      next = 1;
    }
  return self;
}

static id
PVKey (PVPDFFile *file)
{
  return [NSValue valueWithNonretainedObject: file];
}

- (NSUInteger) allocate
{
  return next++;
}

- (NSMutableDictionary *) mapFor: (PVPDFFile *)file
                            from: (NSMutableDictionary *)table
{
  NSMutableDictionary *m = table[PVKey (file)];

  if (m == nil)
    {
      m = [NSMutableDictionary dictionary];
      table[PVKey (file)] = m;
    }
  return m;
}

/* The object, with its references renumbered into the new file and the
   objects they name queued for writing. */
- (id) translate: (id)object from: (PVPDFFile *)file
{
  if ([object isKindOfClass: [PVPDFRef class]])
    {
      NSNumber *old = @([object number]);
      NSNumber *now;

      if ([[file pageObjectNumbers] containsObject: old])
        {
          now = [self mapFor: file from: firstPages][old];
          return now != nil
            ? [PVPDFRef refWithNumber: [now unsignedIntegerValue]
                           generation: 0]
            : (id) [PVPDFKeyword nullValue];
        }
      if ([[file pageTreeNodeNumbers] containsObject: old])
        {
          return [PVPDFKeyword nullValue];
        }
      now = [self mapFor: file from: maps][old];
      if (now == nil)
        {
          now = @([self allocate]);
          [self mapFor: file from: maps][old] = now;
          [queue addObject: @[ PVKey (file), old, now ]];
        }
      return [PVPDFRef refWithNumber: [now unsignedIntegerValue]
                          generation: 0];
    }
  if ([object isKindOfClass: [NSArray class]])
    {
      NSMutableArray *a = [NSMutableArray arrayWithCapacity: [object count]];

      for (id item in object)
        {
          [a addObject: [self translate: item from: file]];
        }
      return a;
    }
  if ([object isKindOfClass: [NSDictionary class]])
    {
      NSMutableDictionary *d = [NSMutableDictionary dictionary];

      for (NSString *key in object)
        {
          id v = [self translate: object[key] from: file];

          if (v != [PVPDFKeyword nullValue])
            {
              d[key] = v;
            }
        }
      return d;
    }
  if ([object isKindOfClass: [PVPDFStream class]])
    {
      return [PVPDFStream streamWithDictionary:
                            [self translate: [object dictionary] from: file]
                                       rawData: [object rawData]];
    }
  return object;
}

- (void) write: (id)object number: (NSUInteger)number
{
  unsigned long long offset = [out length];
  char head[48];

  if ([offsets length] < (number + 1) * sizeof (offset))
    {
      [offsets setLength: (number + 1) * sizeof (offset)];
    }
  ((unsigned long long *) [offsets mutableBytes])[number] = offset;
  snprintf (head, sizeof (head), "%lu 0 obj\n", (unsigned long) number);
  PVAppendC (out, head);
  PVSerialize (out, object);
  PVAppendC (out, "\nendobj\n");
}

- (void) drain
{
  while ([queue count] > 0)
    {
      NSArray *item = queue[0];
      PVPDFFile *file = [item[0] nonretainedObjectValue];
      id object;

      [queue removeObjectAtIndex: 0];
      object = [file objectForNumber: [item[1] unsignedIntegerValue]];
      [self write: [self translate: object from: file]
           number: [item[2] unsignedIntegerValue]];
    }
}

@end

static NSString *
PVDateString (void)
{
  NSDate *now = [NSDate date];
  NSCalendarDate *c = [NSCalendarDate dateWithTimeIntervalSinceReferenceDate:
                                        [now timeIntervalSinceReferenceDate]];

  [c setTimeZone: [NSTimeZone timeZoneWithName: @"UTC"]];
  return [c descriptionWithCalendarFormat: @"D:%Y%m%d%H%M%SZ"];
}

/* 16 bytes that differ from file to file: a hash of what was written
   and of when. Nothing about the computer goes into the file. */
static NSData *
PVFreshID (NSData *written)
{
  const unsigned char *b = [written bytes];
  NSUInteger n = [written length], i;
  unsigned long long h1 = 0xcbf29ce484222325ULL, h2 = 0x84222325cbf29ce4ULL;
  double now = [NSDate timeIntervalSinceReferenceDate];
  unsigned char out[16];

  for (i = 0; i < sizeof (now); i++)
    {
      h1 = (h1 ^ ((const unsigned char *) &now)[i]) * 0x100000001b3ULL;
      h2 = (h2 ^ ((const unsigned char *) &now)[i]) * 0x100000001b3ULL;
    }
  for (i = 0; i < n; i++)
    {
      h1 = (h1 ^ b[i]) * 0x100000001b3ULL;
      h2 = (h2 ^ b[n - 1 - i]) * 0x100000001b3ULL;
    }
  for (i = 0; i < 8; i++)
    {
      out[i] = (unsigned char) (h1 >> (8 * i));
      out[8 + i] = (unsigned char) (h2 >> (8 * i));
    }
  return [NSData dataWithBytes: out length: sizeof (out)];
}

@implementation PVPDFWriter

+ (NSData *) serialize: (id)object
{
  NSMutableData *out = [NSMutableData data];

  PVSerialize (out, object);
  return out;
}

+ (NSString *) reasonFileCannotBeWritten: (PVPDFFile *)file
{
  if (file == nil || [file error] != nil)
    {
      return @"The PDF's structure couldn't be read, so its pages can't be "
             @"changed or copied.";
    }
  if ([file encrypted])
    {
      return @"The PDF is encrypted, so its pages can't be changed or "
             @"copied.";
    }
  return nil;
}

+ (NSData *) dataWithPages: (NSArray *)pages
                   primary: (PVPDFFile *)primary
                     error: (NSError **)error
{
  PVWriteJob *job = [[PVWriteJob alloc] init];
  NSMutableArray *pageNumbers = [NSMutableArray array];
  NSMutableArray *kids = [NSMutableArray array];
  NSString *version = @"1.4";
  NSUInteger catalogNumber, infoNumber = 0, i, xref;
  NSMutableDictionary *catalog, *trailer;
  BOOL primaryKept = NO;
  char line[64];

  if ([pages count] == 0)
    {
      if (error != NULL)
        {
          *error = [NSError errorWithDomain: PVPDFErrorDomain code: 2
                                   userInfo: @{ NSLocalizedDescriptionKey:
                                                  @"A PDF needs at least one "
                                                  @"page." }];
        }
      return nil;
    }
  if (primary == nil)
    {
      primary = [pages[0] file];
    }
  for (PVPage *p in pages)
    {
      NSString *why = [self reasonFileCannotBeWritten: [p file]];

      if (why == nil && [p index] >= [[p file] pageCount])
        {
          why = @"A page is missing from its PDF.";
        }
      if (why != nil)
        {
          if (error != NULL)
            {
              *error = [NSError errorWithDomain: PVPDFErrorDomain code: 3
                                       userInfo: @{ NSLocalizedDescriptionKey:
                                                      why }];
            }
          return nil;
        }
      if ([[[p file] version] compare: version options: NSNumericSearch]
          == NSOrderedDescending)
        {
          version = [[p file] version];
        }
      if ([p file] == primary)
        {
          primaryKept = YES;
        }
    }

  catalogNumber = [job allocate];
  job->pagesNumber = [job allocate];
  /* A page that comes more than once is one page object each time; what
     refers to it (a link, an annotation's /P) means its first copy. */
  for (PVPage *p in pages)
    {
      PVPDFPageInfo *info = [[p file] pages][[p index]];
      NSNumber *old = @([[info ref] number]);
      NSUInteger n = [job allocate];
      NSMutableDictionary *first = [job mapFor: [p file]
                                          from: job->firstPages];

      if (first[old] == nil)
        {
          first[old] = @(n);
        }
      [pageNumbers addObject: @(n)];
      [kids addObject: [PVPDFRef refWithNumber: n generation: 0]];
    }

  snprintf (line, sizeof (line), "%%PDF-%s\n%%\xe2\xe3\xcf\xd3\n",
            [version UTF8String]);
  PVAppendC (job->out, line);

  for (i = 0; i < [pages count]; i++)
    {
      PVPage *p = pages[i];
      PVPDFFile *file = [p file];
      PVPDFPageInfo *info = [file pages][[p index]];
      NSMutableDictionary *d = [[info dictionary] mutableCopy];
      NSUInteger n = [pageNumbers[i] unsignedIntegerValue];
      BOOL first = [[job mapFor: file from: job->firstPages]
                     [@([[info ref] number])] unsignedIntegerValue] == n;
      int rotation = ([info rotation] + 90 * [p quarters]) % 360;

      [d removeObjectForKey: @"Parent"];
      /* Beads belong to article threads, which aren't kept. */
      [d removeObjectForKey: @"B"];
      if (!first)
        {
          /* An annotation belongs to one page; a second copy of the page
             goes without. */
          [d removeObjectForKey: @"Annots"];
        }
      if (d[@"Resources"] == nil && [info resources] != nil)
        {
          d[@"Resources"] = [info resources];
        }
      if (d[@"Resources"] == nil)
        {
          d[@"Resources"] = @{};
        }
      if (d[@"MediaBox"] == nil)
        {
          /* Required; readers take US Letter when it is missing. */
          d[@"MediaBox"] = [info mediaBox] != nil ? [info mediaBox]
            : @[ @0, @0, @612, @792 ];
        }
      if (d[@"CropBox"] == nil && [info cropBox] != nil)
        {
          d[@"CropBox"] = [info cropBox];
        }
      if (rotation != 0)
        {
          d[@"Rotate"] = @(rotation);
        }
      else
        {
          [d removeObjectForKey: @"Rotate"];
        }
      d = [job translate: d from: file];
      d[@"Parent"] = [PVPDFRef refWithNumber: job->pagesNumber generation: 0];
      d[@"Type"] = [PVPDFName nameWithString: @"Page"];
      [job write: d number: n];
    }

  [job write: @{ @"Type": [PVPDFName nameWithString: @"Pages"],
                 @"Kids": kids,
                 @"Count": @([kids count]) }
      number: job->pagesNumber];

  catalog = [NSMutableDictionary dictionary];
  for (i = 0; i < sizeof (PVKeptCatalogKeys) / sizeof (PVKeptCatalogKeys[0]);
       i++)
    {
      NSString *key = PVKeptCatalogKeys[i];
      id value = [primary catalog][key];
      BOOL aboutPages = ![key isEqual: @"ViewerPreferences"]
        && ![key isEqual: @"PageMode"] && ![key isEqual: @"PageLayout"]
        && ![key isEqual: @"Lang"] && ![key isEqual: @"Metadata"];

      /* An outline or a form of a file none of whose pages are kept
         would lead nowhere. */
      if (value == nil || (aboutPages && !primaryKept))
        {
          continue;
        }
      value = [job translate: value from: primary];
      if (value != [PVPDFKeyword nullValue])
        {
          catalog[key] = value;
        }
    }
  catalog[@"Type"] = [PVPDFName nameWithString: @"Catalog"];
  catalog[@"Pages"] = [PVPDFRef refWithNumber: job->pagesNumber generation: 0];
  [job write: catalog number: catalogNumber];

  {
    NSDictionary *info = [primary resolve: [primary trailer][@"Info"]];
    NSMutableDictionary *newInfo;

    newInfo = [info isKindOfClass: [NSDictionary class]]
      ? [[job translate: info from: primary] mutableCopy]
      : [NSMutableDictionary dictionary];
    newInfo[@"ModDate"] = [PVPDFString stringWithText: PVDateString ()];
    infoNumber = [job allocate];
    [job write: newInfo number: infoNumber];
  }

  [job drain];

  xref = [job->out length];
  snprintf (line, sizeof (line), "xref\n0 %lu\n", (unsigned long) job->next);
  PVAppendC (job->out, line);
  PVAppendC (job->out, "0000000000 65535 f\r\n");
  for (i = 1; i < job->next; i++)
    {
      unsigned long long offset = 0;

      if ([job->offsets length] >= (i + 1) * sizeof (offset))
        {
          offset = ((const unsigned long long *) [job->offsets bytes])[i];
        }
      snprintf (line, sizeof (line), "%010llu 00000 n\r\n", offset);
      PVAppendC (job->out, line);
    }

  trailer = [NSMutableDictionary dictionary];
  trailer[@"Size"] = @(job->next);
  trailer[@"Root"] = [PVPDFRef refWithNumber: catalogNumber generation: 0];
  trailer[@"Info"] = [PVPDFRef refWithNumber: infoNumber generation: 0];
  {
    /* The first half of the ID names the document across versions; the
       second this version. */
    NSData *fresh = PVFreshID (job->out);
    NSArray *oldID = [primary resolve: [primary trailer][@"ID"]];
    id permanent = [oldID isKindOfClass: [NSArray class]] && [oldID count] > 0
      && [oldID[0] isKindOfClass: [PVPDFString class]]
      ? oldID[0] : [PVPDFString stringWithData: fresh];

    trailer[@"ID"] = @[ permanent, [PVPDFString stringWithData: fresh] ];
  }
  PVAppendC (job->out, "trailer\n");
  PVSerialize (job->out, trailer);
  snprintf (line, sizeof (line), "\nstartxref\n%lu\n%%%%EOF\n",
            (unsigned long) xref);
  PVAppendC (job->out, line);
  return job->out;
}

@end
