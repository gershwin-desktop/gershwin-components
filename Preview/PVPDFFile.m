/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPDFFile.h"
#include <string.h>

NSString *const PVPDFErrorDomain = @"PVPDFErrorDomain";

/* PDF's own limit on object numbers; a bigger number is damage. */
#define PVMaxObjects 8388608
/* The page tree is never this deep in a sound file. */
#define PVMaxTreeDepth 64

typedef struct
{
  unsigned char type;		/* 0 free, 1 at an offset, 2 in a stream */
  unsigned long long a;		/* offset, or the object stream's number */
  unsigned long long b;		/* generation, or the index in the stream */
} PVXrefEntry;

@implementation PVPDFPageInfo

- (instancetype) initWithRef: (PVPDFRef *)ref
                  dictionary: (NSDictionary *)dict
                   inherited: (NSDictionary *)inherited
{
  if ((self = [super init]) != nil)
    {
      id rotate = dict[@"Rotate"] != nil ? dict[@"Rotate"]
        : inherited[@"Rotate"];
      int degrees = [rotate isKindOfClass: [NSNumber class]]
        ? [rotate intValue] : 0;

      _ref = ref;
      _dictionary = [dict copy];
      _resources = dict[@"Resources"] != nil ? dict[@"Resources"]
        : inherited[@"Resources"];
      _mediaBox = dict[@"MediaBox"] != nil ? dict[@"MediaBox"]
        : inherited[@"MediaBox"];
      _cropBox = dict[@"CropBox"] != nil ? dict[@"CropBox"]
        : inherited[@"CropBox"];
      /* Only multiples of 90 mean anything; readers round the rest
         down, as Poppler does. */
      degrees = ((degrees / 90) * 90 % 360 + 360) % 360;
      _rotation = degrees;
    }
  return self;
}

@end

@implementation PVPDFFile
{
  PVPDFParser *_parser;
  NSMutableData *_xref;		/* PVXrefEntry, by object number */
  NSUInteger _xrefCount;
  NSMutableDictionary *_objects;	/* number -> object, or NSNull */
  NSMutableDictionary *_objectStreams;	/* number -> array of objects */
  NSMutableSet *_loading;
  NSUInteger _headerOffset;
}

+ (PVPDFFile *) fileWithData: (NSData *)data
{
  return [[self alloc] initWithData: data];
}

+ (PVPDFFile *) fileWithContentsOfFile: (NSString *)path
{
  NSData *data = [NSData dataWithContentsOfMappedFile: path];
  PVPDFFile *file;

  if (data == nil)
    {
      data = [NSData data];
    }
  file = [self fileWithData: data];
  file.path = path;
  return file;
}

- (NSError *) failure: (NSString *)why
{
  return [NSError errorWithDomain: PVPDFErrorDomain code: 1
                         userInfo: @{ NSLocalizedDescriptionKey: why }];
}

- (instancetype) initWithData: (NSData *)data
{
  if ((self = [super init]) == nil)
    {
      return nil;
    }
  _data = data;
  _parser = [[PVPDFParser alloc] initWithData: data];
  _parser.resolver = self;
  _xref = [NSMutableData data];
  _objects = [NSMutableDictionary dictionary];
  _objectStreams = [NSMutableDictionary dictionary];
  _loading = [NSMutableSet set];
  _pages = @[];
  _pageObjectNumbers = [NSSet set];
  _pageTreeNodeNumbers = [NSSet set];
  if (![self readHeader])
    {
      _error = [self failure: @"The file isn't a PDF."];
      return self;
    }
  if (![self readCrossReference] || ![self readPages])
    {
      /* Damaged: find the objects by scanning, as other readers do. */
      [self reset];
      if (![self repair] || ![self readPages])
        {
          _error = [self failure: @"The PDF is damaged: its pages can't be "
                                  @"found."];
          return self;
        }
    }
  _encrypted = _trailer[@"Encrypt"] != nil;
  return self;
}

- (void) reset
{
  [_xref setLength: 0];
  _xrefCount = 0;
  [_objects removeAllObjects];
  [_objectStreams removeAllObjects];
  _trailer = nil;
  _catalog = nil;
}

/* ---- the header ---- */

- (BOOL) readHeader
{
  const unsigned char *b = [_data bytes];
  NSUInteger n = MIN ([_data length], (NSUInteger) 1024), i;

  for (i = 0; i + 8 <= n; i++)
    {
      if (memcmp (b + i, "%PDF-", 5) == 0)
        {
          NSUInteger end = i + 5;

          while (end < n && ((b[end] >= '0' && b[end] <= '9')
                             || b[end] == '.'))
            {
              end++;
            }
          _version = [[NSString alloc]
                       initWithBytes: b + i + 5 length: end - i - 5
                            encoding: NSASCIIStringEncoding];
          if ([_version length] == 0)
            {
              _version = @"1.4";
            }
          /* Junk before the header moves every offset by as much. */
          _headerOffset = i;
          return YES;
        }
    }
  return NO;
}

/* ---- cross-reference ---- */

- (void) setEntry: (PVXrefEntry)entry for: (unsigned long long)number
        overwrite: (BOOL)overwrite
{
  PVXrefEntry *entries;

  if (number >= PVMaxObjects)
    {
      return;
    }
  if (number >= _xrefCount)
    {
      NSUInteger count = (NSUInteger) number + 1;

      [_xref setLength: count * sizeof (PVXrefEntry)];
      _xrefCount = count;
    }
  entries = [_xref mutableBytes];
  /* Read newest first: an older section doesn't replace what a newer
     one said. */
  if (entries[number].type != 0 && !overwrite)
    {
      return;
    }
  entries[number] = entry;
}

- (PVXrefEntry) entryFor: (NSUInteger)number
{
  PVXrefEntry none = { 0, 0, 0 };

  if (number >= _xrefCount)
    {
      return none;
    }
  return ((PVXrefEntry *) [_xref bytes])[number];
}

/* A classic "xref" table, already past the keyword. Its entries in
   *entries, its trailer returned. */
- (NSDictionary *) readTableInto: (NSMutableArray *)entries
{
  for (;;)
    {
      unsigned long long start, count, i;

      if ([_parser readKeyword: @"trailer"])
        {
          id trailer = [_parser parseObject];

          return [trailer isKindOfClass: [NSDictionary class]] ? trailer : nil;
        }
      if (![_parser readInteger: &start] || ![_parser readInteger: &count])
        {
          return nil;
        }
      for (i = 0; i < count; i++)
        {
          unsigned long long offset, gen;

          if (![_parser readInteger: &offset] || ![_parser readInteger: &gen])
            {
              return nil;
            }
          if ([_parser readKeyword: @"n"])
            {
              /* Offset 0 can't be an object: some writers mark free
                 entries that way. */
              if (offset > 0)
                {
                  [entries addObject: @[ @(start + i), @(offset), @(gen) ]];
                }
            }
          else if (![_parser readKeyword: @"f"])
            {
              return nil;
            }
        }
    }
}

static unsigned long long
PVField (const unsigned char *p, NSUInteger width)
{
  unsigned long long v = 0;
  NSUInteger i;

  for (i = 0; i < width; i++)
    {
      v = (v << 8) | p[i];
    }
  return v;
}

/* A cross-reference stream's entries. */
- (BOOL) readXrefStream: (PVPDFStream *)stream
{
  NSDictionary *d = [stream dictionary];
  NSArray *w = d[@"W"];
  NSArray *index = d[@"Index"];
  NSData *data = [stream decodedData];
  NSUInteger w0, w1, w2, row, i, at = 0;
  const unsigned char *b;

  if (![w isKindOfClass: [NSArray class]] || [w count] < 3 || data == nil)
    {
      return NO;
    }
  w0 = [w[0] unsignedIntegerValue];
  w1 = [w[1] unsignedIntegerValue];
  w2 = [w[2] unsignedIntegerValue];
  row = w0 + w1 + w2;
  if (row == 0 || w0 > 8 || w1 > 8 || w2 > 8)
    {
      return NO;
    }
  if (![index isKindOfClass: [NSArray class]])
    {
      index = @[ @0, d[@"Size"] != nil ? d[@"Size"] : @0 ];
    }
  b = [data bytes];
  for (i = 0; i + 1 < [index count]; i += 2)
    {
      unsigned long long start = [index[i] unsignedLongLongValue];
      unsigned long long count = [index[i + 1] unsignedLongLongValue], k;

      for (k = 0; k < count; k++)
        {
          const unsigned char *p;
          PVXrefEntry e;

          if ((at + 1) * row > [data length])
            {
              return YES;
            }
          p = b + at * row;
          at++;
          e.type = w0 == 0 ? 1 : (unsigned char) PVField (p, w0);
          e.a = PVField (p + w0, w1);
          e.b = PVField (p + w0 + w1, w2);
          if (e.type == 1 || e.type == 2)
            {
              [self setEntry: e for: start + k overwrite: NO];
            }
        }
    }
  return YES;
}

- (void) mergeTrailer: (NSDictionary *)section
{
  NSMutableDictionary *t = [NSMutableDictionary dictionaryWithDictionary:
                                                  section];

  /* The newest section's keys win; older ones only fill gaps. */
  [t addEntriesFromDictionary: _trailer != nil ? _trailer : @{}];
  [t removeObjectForKey: @"Prev"];
  [t removeObjectForKey: @"XRefStm"];
  _trailer = t;
}

- (NSUInteger) startXref
{
  const unsigned char *b = [_data bytes];
  NSUInteger n = [_data length], i, from = n > 2048 ? n - 2048 : 0;
  unsigned long long offset;

  for (i = n >= 9 ? n - 9 : 0; i + 9 <= n && i >= from; i--)
    {
      if (memcmp (b + i, "startxref", 9) == 0)
        {
          _parser.position = i + 9;
          if ([_parser readInteger: &offset])
            {
              return (NSUInteger) offset;
            }
          return NSNotFound;
        }
      if (i == 0)
        {
          break;
        }
    }
  return NSNotFound;
}

/* The section at offset, its entries recorded; returns its trailer (or
   the cross-reference stream's dictionary), nil when there is none. */
- (NSDictionary *) readSectionAt: (NSUInteger)offset
{
  if (offset >= [_data length])
    {
      return nil;
    }
  _parser.position = offset;
  if ([_parser readKeyword: @"xref"])
    {
      NSMutableArray *entries = [NSMutableArray array];
      NSDictionary *trailer = [self readTableInto: entries];
      id stm;

      if (trailer == nil)
        {
          return nil;
        }
      /* A hybrid file lists in its stream the objects the table calls
         free, so that older readers ignore them: the stream first. */
      stm = trailer[@"XRefStm"];
      if ([stm isKindOfClass: [NSNumber class]])
        {
          PVPDFStream *s;

          _parser.position = [stm unsignedIntegerValue] + _headerOffset;
          s = [_parser parseIndirectObject: NULL generation: NULL];
          if ([s isKindOfClass: [PVPDFStream class]])
            {
              (void) [self readXrefStream: s];
            }
        }
      for (NSArray *e in entries)
        {
          PVXrefEntry entry = { 1, [e[1] unsignedLongLongValue],
                                [e[2] unsignedLongLongValue] };

          [self setEntry: entry for: [e[0] unsignedLongLongValue]
               overwrite: NO];
        }
      return trailer;
    }
  else
    {
      PVPDFStream *s = [_parser parseIndirectObject: NULL generation: NULL];

      if (![s isKindOfClass: [PVPDFStream class]]
          || ![PVPDFNameValue ([s dictionary][@"Type"]) isEqual: @"XRef"]
          || ![self readXrefStream: s])
        {
          return nil;
        }
      return [s dictionary];
    }
}

- (BOOL) readCrossReference
{
  NSUInteger offset = [self startXref];
  NSMutableSet *seen = [NSMutableSet set];

  if (offset == NSNotFound)
    {
      return NO;
    }
  offset += _headerOffset;
  while (offset != NSNotFound && ![seen containsObject: @(offset)])
    {
      NSDictionary *section;
      id prev;

      [seen addObject: @(offset)];
      section = [self readSectionAt: offset];
      if (section == nil)
        {
          return NO;
        }
      prev = section[@"Prev"];
      [self mergeTrailer: section];
      offset = [prev isKindOfClass: [NSNumber class]]
        ? [prev unsignedIntegerValue] + _headerOffset : NSNotFound;
    }
  return _trailer[@"Root"] != nil && [self offsetsAreSound];
}

/* Every object the cross-reference puts at an offset starts there. A
   file edited by a tool that didn't update the offsets is read as a
   damaged one. */
- (BOOL) offsetsAreSound
{
  const PVXrefEntry *entries = [_xref bytes];
  NSUInteger i;

  for (i = 0; i < _xrefCount; i++)
    {
      unsigned long long num, gen;

      if (entries[i].type != 1)
        {
          continue;
        }
      _parser.position = (NSUInteger) entries[i].a + _headerOffset;
      if (_parser.position >= [_data length]
          || ![_parser readInteger: &num] || num != i
          || ![_parser readInteger: &gen] || ![_parser readKeyword: @"obj"])
        {
          return NO;
        }
    }
  return YES;
}

/* ---- repairing ---- */

- (BOOL) repair
{
  const unsigned char *b = [_data bytes];
  NSUInteger n = [_data length], i;
  NSMutableDictionary *trailer = nil;
  NSDictionary *catalogRef = nil;

  _repaired = YES;
  for (i = 1; i + 3 <= n; i++)
    {
      NSUInteger p, genEnd, numEnd, numStart;
      unsigned long long num = 0, gen = 0;

      if (b[i] != 'o' || memcmp (b + i, "obj", 3) != 0
          || !PVPDFIsWhiteSpace (b[i - 1])
          || (i + 3 < n && !PVPDFIsWhiteSpace (b[i + 3])
              && !PVPDFIsDelimiter (b[i + 3])))
        {
          continue;
        }
      /* Back over "<num> <gen> ". */
      p = i;
      while (p > 0 && PVPDFIsWhiteSpace (b[p - 1]))
        {
          p--;
        }
      genEnd = p;
      while (p > 0 && b[p - 1] >= '0' && b[p - 1] <= '9')
        {
          p--;
        }
      if (p == genEnd || p == 0 || !PVPDFIsWhiteSpace (b[p - 1]))
        {
          continue;
        }
      while (p > 0 && PVPDFIsWhiteSpace (b[p - 1]))
        {
          p--;
        }
      numEnd = p;
      while (p > 0 && b[p - 1] >= '0' && b[p - 1] <= '9')
        {
          p--;
        }
      numStart = p;
      if (numStart == numEnd
          || (numStart > 0 && !PVPDFIsWhiteSpace (b[numStart - 1])
              && !PVPDFIsDelimiter (b[numStart - 1])))
        {
          continue;
        }
      for (p = numStart; p < numEnd; p++)
        {
          num = num * 10 + (b[p] - '0');
        }
      for (p = genEnd; p < i && b[p] >= '0' && b[p] <= '9'; p++)
        {
          gen = gen * 10 + (b[p] - '0');
        }
      {
        PVXrefEntry e = { 1, numStart, gen };

        /* Later definitions are later updates: they win. */
        [self setEntry: e for: num overwrite: YES];
      }
    }
  for (i = 0; i + 7 <= n; i++)
    {
      if (b[i] == 't' && memcmp (b + i, "trailer", 7) == 0)
        {
          id t;

          _parser.position = i + 7;
          t = [_parser parseObject];
          if ([t isKindOfClass: [NSDictionary class]] && t[@"Root"] != nil)
            {
              if (trailer == nil)
                {
                  trailer = [NSMutableDictionary dictionary];
                }
              [trailer addEntriesFromDictionary: t];
            }
        }
    }
  /* Objects in object streams, unless defined on their own too; and
     the catalog, when no trailer names it. */
  for (i = 0; i < _xrefCount; i++)
    {
      PVXrefEntry e = [self entryFor: i];
      id object;

      if (e.type != 1)
        {
          continue;
        }
      object = [self objectForNumber: i];
      if ([object isKindOfClass: [PVPDFStream class]])
        {
          NSDictionary *d = [object dictionary];

          if ([PVPDFNameValue (d[@"Type"]) isEqual: @"ObjStm"])
            {
              NSArray *numbers = [self numbersInObjectStream: object];
              NSUInteger k;

              for (k = 0; k < [numbers count]; k++)
                {
                  PVXrefEntry c = { 2, i, k };

                  [self setEntry: c for: [numbers[k] unsignedLongLongValue]
                       overwrite: NO];
                }
            }
          else if ([PVPDFNameValue (d[@"Type"]) isEqual: @"XRef"]
                   && d[@"Root"] != nil && trailer == nil)
            {
              trailer = [NSMutableDictionary dictionaryWithDictionary: d];
            }
        }
    }
  [_objects removeAllObjects];
  if (trailer == nil || ![[self resolve: trailer[@"Root"]]
                           isKindOfClass: [NSDictionary class]])
    {
      for (i = 0; i < _xrefCount; i++)
        {
          id object = [self objectForNumber: i];

          if ([object isKindOfClass: [NSDictionary class]]
              && [PVPDFNameValue (object[@"Type"]) isEqual: @"Catalog"])
            {
              catalogRef = (id) [PVPDFRef refWithNumber: i generation: 0];
            }
        }
      if (catalogRef == nil)
        {
          return NO;
        }
      if (trailer == nil)
        {
          trailer = [NSMutableDictionary dictionary];
        }
      trailer[@"Root"] = catalogRef;
    }
  [trailer removeObjectForKey: @"Prev"];
  [trailer removeObjectForKey: @"XRefStm"];
  _trailer = trailer;
  return YES;
}

/* ---- objects ---- */

- (NSUInteger) objectCount
{
  return _xrefCount;
}

- (NSArray *) numbersInObjectStream: (PVPDFStream *)stream
{
  NSDictionary *d = [stream dictionary];
  NSData *data = [stream decodedData];
  NSUInteger count = [d[@"N"] unsignedIntegerValue], k;
  NSMutableArray *numbers = [NSMutableArray array];
  PVPDFParser *p;

  if (data == nil)
    {
      return numbers;
    }
  p = [[PVPDFParser alloc] initWithData: data];
  for (k = 0; k < count; k++)
    {
      unsigned long long num, offset;

      if (![p readInteger: &num] || ![p readInteger: &offset])
        {
          break;
        }
      [numbers addObject: @(num)];
    }
  return numbers;
}

/* Every object of an object stream, in order; NSNull where one can't be
   read. */
- (NSArray *) objectsInStream: (NSUInteger)number
{
  NSArray *objects = _objectStreams[@(number)];
  PVPDFStream *stream;
  NSData *data;
  NSUInteger count, first, k;
  NSMutableArray *offsets, *result;
  PVPDFParser *p;

  if (objects != nil)
    {
      return objects;
    }
  result = [NSMutableArray array];
  _objectStreams[@(number)] = result;
  stream = [self objectForNumber: number];
  if (![stream isKindOfClass: [PVPDFStream class]])
    {
      return result;
    }
  data = [stream decodedData];
  count = [[stream dictionary][@"N"] unsignedIntegerValue];
  first = [[stream dictionary][@"First"] unsignedIntegerValue];
  if (data == nil)
    {
      return result;
    }
  p = [[PVPDFParser alloc] initWithData: data];
  p.resolver = self;
  offsets = [NSMutableArray array];
  for (k = 0; k < count; k++)
    {
      unsigned long long num, offset;

      if (![p readInteger: &num] || ![p readInteger: &offset])
        {
          break;
        }
      [offsets addObject: @(offset)];
    }
  for (k = 0; k < [offsets count]; k++)
    {
      id object;

      p.position = first + [offsets[k] unsignedIntegerValue];
      object = [p parseObject];
      [result addObject: object != nil ? object : [NSNull null]];
    }
  return result;
}

- (id) loadObject: (NSUInteger)number
{
  PVXrefEntry e = [self entryFor: number];

  if (e.type == 1)
    {
      NSUInteger found;
      id object;

      _parser.position = (NSUInteger) e.a + (_repaired ? 0 : _headerOffset);
      object = [_parser parseIndirectObject: &found generation: NULL];
      if (object == nil || found != number)
        {
          return nil;
        }
      return object;
    }
  if (e.type == 2)
    {
      NSArray *objects;

      /* An object stream can't sit in an object stream. */
      if ([self entryFor: (NSUInteger) e.a].type != 1)
        {
          return nil;
        }
      objects = [self objectsInStream: (NSUInteger) e.a];
      if (e.b < [objects count] && objects[(NSUInteger) e.b] != [NSNull null])
        {
          return objects[(NSUInteger) e.b];
        }
    }
  return nil;
}

- (id) objectForNumber: (NSUInteger)number
{
  NSNumber *key = @(number);
  id object = _objects[key];

  if (object != nil)
    {
      return object == [NSNull null] ? nil : object;
    }
  /* A stream whose length refers to itself, or worse, ends here. */
  if ([_loading containsObject: key])
    {
      return nil;
    }
  [_loading addObject: key];
  {
    NSUInteger saved = _parser.position;

    object = [self loadObject: number];
    _parser.position = saved;
  }
  [_loading removeObject: key];
  if (object == [PVPDFKeyword nullValue])
    {
      object = nil;
    }
  _objects[key] = object != nil ? object : [NSNull null];
  return object;
}

- (id) resolve: (id)object
{
  int hops = 0;

  while ([object isKindOfClass: [PVPDFRef class]] && hops++ < 32)
    {
      object = [self objectForNumber: [(PVPDFRef *) object number]];
    }
  return [object isKindOfClass: [PVPDFRef class]] ? nil : object;
}

/* ---- pages ---- */

- (void) walk: (id)node
    inherited: (NSDictionary *)inherited
        depth: (int)depth
        pages: (NSMutableArray *)pages
      visited: (NSMutableSet *)visited
        nodes: (NSMutableSet *)nodes
{
  NSDictionary *dict;
  NSString *type;
  id kids;

  if (![node isKindOfClass: [PVPDFRef class]] || depth > PVMaxTreeDepth
      || [visited containsObject: @([node number])])
    {
      return;
    }
  [visited addObject: @([node number])];
  dict = [self resolve: node];
  if (![dict isKindOfClass: [NSDictionary class]])
    {
      return;
    }
  type = PVPDFNameValue (dict[@"Type"]);
  kids = [self resolve: dict[@"Kids"]];
  if ([type isEqual: @"Pages"]
      || (type == nil && [kids isKindOfClass: [NSArray class]]))
    {
      NSMutableDictionary *down = [inherited mutableCopy];

      for (NSString *k in @[ @"Resources", @"MediaBox", @"CropBox",
                             @"Rotate" ])
        {
          if (dict[k] != nil)
            {
              down[k] = dict[k];
            }
        }
      [nodes addObject: @([node number])];
      if ([kids isKindOfClass: [NSArray class]])
        {
          for (id kid in kids)
            {
              [self walk: kid inherited: down depth: depth + 1 pages: pages
                 visited: visited nodes: nodes];
            }
        }
      return;
    }
  [pages addObject: [[PVPDFPageInfo alloc] initWithRef: node
                                             dictionary: dict
                                              inherited: inherited]];
}

- (BOOL) readPages
{
  NSMutableArray *pages = [NSMutableArray array];
  NSMutableSet *visited = [NSMutableSet set];
  NSMutableSet *nodes = [NSMutableSet set];
  NSMutableSet *numbers = [NSMutableSet set];
  NSDictionary *root = [self resolve: _trailer[@"Root"]];
  NSString *v;

  if (![root isKindOfClass: [NSDictionary class]])
    {
      return NO;
    }
  _catalog = root;
  [self walk: root[@"Pages"] inherited: @{} depth: 0 pages: pages
     visited: visited nodes: nodes];
  if ([pages count] == 0)
    {
      return NO;
    }
  for (PVPDFPageInfo *p in pages)
    {
      [numbers addObject: @([[p ref] number])];
    }
  _pages = pages;
  _pageObjectNumbers = numbers;
  _pageTreeNodeNumbers = nodes;
  v = PVPDFNameValue (root[@"Version"]);
  if (v != nil && [v compare: _version options: NSNumericSearch]
      == NSOrderedDescending)
    {
      _version = [v copy];
    }
  return YES;
}

- (NSUInteger) pageCount
{
  return [_pages count];
}

@end
