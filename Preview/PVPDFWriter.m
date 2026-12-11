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
#include <ctype.h>
#include <stdlib.h>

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

/* Streams a producer left uncompressed (content streams of simple
   writers, fonts, pictures stored raw) are deflated, which PDF readers
   have understood since PDF 1.2. XMP metadata stays readable, as the
   standard recommends, for tools that look for it without reading PDF. */
static PVPDFStream *
PVCompressed (PVPDFStream *stream)
{
  NSDictionary *d = [stream dictionary];
  NSData *raw = [stream rawData], *packed;
  NSMutableDictionary *nd;

  if (d[@"Filter"] != nil || [raw length] < 64
      || [PVPDFNameValue (d[@"Type"]) isEqualToString: @"Metadata"])
    {
      return stream;
    }
  packed = PVPDFDeflate (raw);
  if (packed == nil || [packed length] >= [raw length])
    {
      return stream;
    }
  nd = [d mutableCopy];
  nd[@"Filter"] = [PVPDFName nameWithString: @"FlateDecode"];
  [nd removeObjectForKey: @"DecodeParms"];
  return [PVPDFStream streamWithDictionary: nd rawData: packed];
}

/* Every name in a content stream: what it can take from its resources.
   Names in strings or inline pictures count too, which can only keep a
   resource too many, never drop one that is used. */
static void
PVCollectNames (NSData *content, NSMutableSet *names)
{
  const unsigned char *b = [content bytes];
  NSUInteger n = [content length], i = 0;

  while (i < n)
    {
      NSMutableData *name;

      if (b[i] != '/')
        {
          i++;
          continue;
        }
      name = [NSMutableData data];
      for (i++; i < n; i++)
        {
          unsigned char c = b[i];

          if (c <= ' ' || c > '~' || PVPDFIsDelimiter (c))
            {
              break;
            }
          if (c == '#' && i + 2 < n && isxdigit (b[i + 1])
              && isxdigit (b[i + 2]))
            {
              char hex[3] = { (char) b[i + 1], (char) b[i + 2], 0 };

              c = (unsigned char) strtol (hex, NULL, 16);
              i += 2;
            }
          [name appendBytes: &c length: 1];
        }
      [names addObject: [[NSString alloc] initWithData: name
                                              encoding:
                                                NSISOLatin1StringEncoding]];
    }
}

/* The decoded content of a stream, or of each in an array; NO when one
   can't be decoded (a filter only Poppler knows), and then nothing is
   pruned. */
static BOOL
PVContentNames (PVPDFFile *file, id contents, NSMutableSet *names)
{
  contents = [file resolve: contents];
  if (contents == nil)
    {
      return YES;
    }
  if ([contents isKindOfClass: [NSArray class]])
    {
      for (id part in contents)
        {
          if (!PVContentNames (file, part, names))
            {
              return NO;
            }
        }
      return YES;
    }
  if ([contents isKindOfClass: [PVPDFStream class]])
    {
      NSData *d = [contents decodedData];

      if (d == nil)
        {
          return NO;
        }
      PVCollectNames (d, names);
      return YES;
    }
  return NO;
}

static NSString *const PVResourceKinds[] = {
  @"Font", @"XObject", @"ExtGState", @"ColorSpace", @"Pattern", @"Shading",
  @"Properties"
};

/* The page's resources with only what its content names: producers often
   give every page one dictionary with the fonts and pictures of all
   pages, and a few pages copied out of a long document should not carry
   the rest along. A form drawn by the page that has no resources of its
   own draws with the page's, so what it names counts as well. nil when
   nothing can go, so pages that share a dictionary still share it. */
static NSDictionary *
PVPrunedResources (PVPDFFile *file, id resources, id contents)
{
  NSDictionary *res = [file resolve: resources];
  NSMutableSet *names = [NSMutableSet set], *seen = [NSMutableSet set];
  NSMutableDictionary *pruned;
  NSDictionary *xobjects;
  BOOL dropped = NO, grew = YES;
  NSUInteger k, rounds = 0;

  if (![res isKindOfClass: [NSDictionary class]]
      || !PVContentNames (file, contents, names))
    {
      return nil;
    }
  xobjects = [file resolve: res[@"XObject"]];
  while (grew && [xobjects isKindOfClass: [NSDictionary class]]
         && rounds++ < 32)
    {
      grew = NO;
      for (NSString *key in xobjects)
        {
          PVPDFStream *form;

          if (![names containsObject: key] || [seen containsObject: key])
            {
              continue;
            }
          [seen addObject: key];
          form = [file resolve: xobjects[key]];
          if (![form isKindOfClass: [PVPDFStream class]]
              || ![PVPDFNameValue ([form dictionary][@"Subtype"])
                    isEqualToString: @"Form"]
              || [form dictionary][@"Resources"] != nil)
            {
              continue;
            }
          if (!PVContentNames (file, form, names))
            {
              return nil;
            }
          grew = YES;
        }
    }
  pruned = [res mutableCopy];
  for (k = 0; k < sizeof (PVResourceKinds) / sizeof (PVResourceKinds[0]);
       k++)
    {
      NSDictionary *kind = [file resolve: res[PVResourceKinds[k]]];
      NSMutableDictionary *kept;

      if (![kind isKindOfClass: [NSDictionary class]])
        {
          continue;
        }
      kept = [NSMutableDictionary dictionary];
      for (NSString *key in kind)
        {
          if ([names containsObject: key])
            {
              kept[key] = kind[key];
            }
        }
      if ([kept count] < [kind count])
        {
          dropped = YES;
          pruned[PVResourceKinds[k]] = kept;
        }
    }
  return dropped ? pruned : nil;
}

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

/* One file being written. */
@interface PVWriteJob : NSObject
{
@public
  NSMutableData *out;
  NSMutableData *offsets;	/* unsigned long long, by new number */
  NSMutableDictionary *objects;	/* new number -> object, until written */
  PVPDFString *permanentID;	/* the document's, from the main file */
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
      objects = [NSMutableDictionary dictionary];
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
      NSMutableDictionary *d = [[object dictionary] mutableCopy];

      /* Written again from the data itself: an indirect length would
         only leave an object nothing needs. */
      [d removeObjectForKey: @"Length"];
      return PVCompressed ([PVPDFStream streamWithDictionary:
                                          [self translate: d from: file]
                                                     rawData: [object rawData]]);
    }
  return object;
}

/* Kept until the end, when it is known which objects can go together
   into object streams. */
- (void) write: (id)object number: (NSUInteger)number
{
  objects[@(number)] = object;
}

- (void) emit: (id)object number: (NSUInteger)number
{
  unsigned long long offset = [out length];
  char head[48];

  [self setOffset: offset of: number];
  snprintf (head, sizeof (head), "%lu 0 obj\n", (unsigned long) number);
  PVAppendC (out, head);
  PVSerialize (out, object);
  PVAppendC (out, "\nendobj\n");
}

- (void) setOffset: (unsigned long long)offset of: (NSUInteger)number
{
  if ([offsets length] < (number + 1) * sizeof (offset))
    {
      [offsets setLength: (number + 1) * sizeof (offset)];
    }
  ((unsigned long long *) [offsets mutableBytes])[number] = offset;
}

- (unsigned long long) offsetOf: (NSUInteger)number
{
  if ([offsets length] < (number + 1) * sizeof (unsigned long long))
    {
      return 0;
    }
  return ((const unsigned long long *) [offsets bytes])[number];
}

/* The first half of the ID names the document across versions; the
   second this version, a hash of what was written. */
- (NSArray *) fileID
{
  PVPDFString *fresh = [PVPDFString stringWithData: PVFreshID (out)];

  return @[ permanentID != nil ? permanentID : fresh, fresh ];
}

- (void) finishClassicWithTrailer: (NSMutableDictionary *)trailer
{
  NSUInteger i, xref;
  char line[64];

  for (i = 1; i < next; i++)
    {
      if (objects[@(i)] != nil)
        {
          [self emit: objects[@(i)] number: i];
        }
    }
  xref = [out length];
  snprintf (line, sizeof (line), "xref\n0 %lu\n", (unsigned long) next);
  PVAppendC (out, line);
  PVAppendC (out, "0000000000 65535 f\r\n");
  for (i = 1; i < next; i++)
    {
      if (objects[@(i)] != nil)
        {
          snprintf (line, sizeof (line), "%010llu 00000 n\r\n",
                    [self offsetOf: i]);
        }
      else
        {
          snprintf (line, sizeof (line), "0000000000 00001 f\r\n");
        }
      PVAppendC (out, line);
    }
  trailer[@"Size"] = @(next);
  trailer[@"ID"] = [self fileID];
  PVAppendC (out, "trailer\n");
  PVSerialize (out, trailer);
  snprintf (line, sizeof (line), "\nstartxref\n%lu\n%%%%EOF\n",
            (unsigned long) xref);
  PVAppendC (out, line);
}

static void
PVPutField (NSMutableData *row, unsigned long long v, int width)
{
  int i;

  for (i = width - 1; i >= 0; i--)
    {
      unsigned char b = (unsigned char) (v >> (8 * i));

      [row appendBytes: &b length: 1];
    }
}

/* Objects that aren't streams go, a hundred or two at a time, into
   compressed object streams, and the cross-reference is a compressed
   stream too: dictionaries are most of a PDF's structure, and they
   compress well. */
- (void) finishCompactWithTrailer: (NSMutableDictionary *)trailer
{
  enum { PVPerObjectStream = 200 };
  NSUInteger count = next, i, k, xrefNumber, size;
  NSMutableArray *packed = [NSMutableArray array];
  NSMutableData *rows = [NSMutableData data];
  unsigned long long *inStream = calloc (count + 1, sizeof (*inStream));
  unsigned short *indexIn = calloc (count + 1, sizeof (*indexIn));
  unsigned long long biggest;
  NSMutableDictionary *x;
  int w2;
  char line[64];

  for (i = 1; i < count; i++)
    {
      id object = objects[@(i)];

      if (object != nil && ![object isKindOfClass: [PVPDFStream class]])
        {
          [packed addObject: @(i)];
        }
      else if (object != nil)
        {
          [self emit: object number: i];
        }
    }
  for (k = 0; k < [packed count]; k += PVPerObjectStream)
    {
      NSUInteger n = MIN ((NSUInteger) PVPerObjectStream, [packed count] - k);
      NSUInteger streamNumber = next++, j;
      NSMutableData *head = [NSMutableData data], *body = [NSMutableData data];
      NSMutableData *all;
      NSData *deflated;

      for (j = 0; j < n; j++)
        {
          NSUInteger number = [packed[k + j] unsignedIntegerValue];

          snprintf (line, sizeof (line), "%lu %lu ", (unsigned long) number,
                    (unsigned long) [body length]);
          PVAppendC (head, line);
          PVSerialize (body, objects[@(number)]);
          PVAppendC (body, "\n");
          inStream[number] = streamNumber;
          indexIn[number] = (unsigned short) j;
        }
      all = [head mutableCopy];
      [all appendData: body];
      deflated = PVPDFDeflate (all);
      [self emit: [PVPDFStream streamWithDictionary:
                                 @{ @"Type": [PVPDFName nameWithString:
                                                          @"ObjStm"],
                                    @"N": @(n),
                                    @"First": @([head length]),
                                    @"Filter": [PVPDFName nameWithString:
                                                            @"FlateDecode"] }
                                            rawData: deflated]
           number: streamNumber];
    }

  xrefNumber = next++;
  size = next;
  [self setOffset: [out length] of: xrefNumber];
  biggest = MAX ([out length], (unsigned long long) size);
  for (w2 = 1; w2 < 8 && (biggest >> (8 * w2)) != 0; w2++)
    {
    }
  for (i = 0; i < size; i++)
    {
      if (i == 0 || (i < count && objects[@(i)] == nil))
        {
          /* Free: the head of the free list, or a number not used. */
          PVPutField (rows, 0, 1);
          PVPutField (rows, 0, w2);
          PVPutField (rows, i == 0 ? 65535 : 1, 2);
        }
      else if (i < count && inStream[i] != 0)
        {
          PVPutField (rows, 2, 1);
          PVPutField (rows, inStream[i], w2);
          PVPutField (rows, indexIn[i], 2);
        }
      else
        {
          PVPutField (rows, 1, 1);
          PVPutField (rows, [self offsetOf: i], w2);
          PVPutField (rows, 0, 2);
        }
    }
  free (inStream);
  free (indexIn);

  x = [trailer mutableCopy];
  x[@"Type"] = [PVPDFName nameWithString: @"XRef"];
  x[@"Size"] = @(size);
  x[@"W"] = @[ @1, @(w2), @2 ];
  x[@"Filter"] = [PVPDFName nameWithString: @"FlateDecode"];
  x[@"ID"] = [self fileID];
  [self emit: [PVPDFStream streamWithDictionary: x
                                        rawData: PVPDFDeflate (rows)]
      number: xrefNumber];
  snprintf (line, sizeof (line), "startxref\n%llu\n%%%%EOF\n",
            [self offsetOf: xrefNumber]);
  PVAppendC (out, line);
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
  NSUInteger catalogNumber, infoNumber = 0, i;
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
      else
        {
          NSDictionary *pruned = PVPrunedResources (file, d[@"Resources"],
                                                    d[@"Contents"]);

          if (pruned != nil)
            {
              d[@"Resources"] = pruned;
            }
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

  trailer = [NSMutableDictionary dictionary];
  trailer[@"Root"] = [PVPDFRef refWithNumber: catalogNumber generation: 0];
  trailer[@"Info"] = [PVPDFRef refWithNumber: infoNumber generation: 0];
  {
    NSArray *oldID = [primary resolve: [primary trailer][@"ID"]];

    if ([oldID isKindOfClass: [NSArray class]] && [oldID count] > 0
        && [oldID[0] isKindOfClass: [PVPDFString class]])
      {
        job->permanentID = oldID[0];
      }
  }

  /* Object streams and a cross-reference stream came with PDF 1.5; an
     older file keeps a classic table, so that readers of its version
     still read it. */
  if ([version compare: @"1.5" options: NSNumericSearch]
      != NSOrderedAscending)
    {
      [job finishCompactWithTrailer: trailer];
    }
  else
    {
      [job finishClassicWithTrailer: trailer];
    }
  return job->out;
}

@end
