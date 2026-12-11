/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPDFOutline.h"
#import "PVPDFFile.h"
#import "PVPDFObjects.h"

/* Outlines come from files that may be damaged or made to hurt: entries
   that point back at each other, trees too deep for the stack, name
   trees that loop. These bound the work whatever the file says. */
static const NSUInteger PVOutlineMaxItems = 100000;
static const NSUInteger PVOutlineMaxDepth = 64;
static const NSUInteger PVDestMaxHops = 8;
static const NSUInteger PVNameTreeMaxDepth = 32;

@interface PVPDFOutlineItem ()
@property (nonatomic, readwrite, copy) NSString *title;
@property (nonatomic, readwrite) NSUInteger pageObject;
@property (nonatomic, readwrite, copy) NSArray *children;
@property (nonatomic, readwrite) BOOL open;
@end

/* One reading of one file's outline. */
@interface PVOutlineReader : NSObject
{
  PVPDFFile *file;
  NSMutableSet *visited;	/* object numbers of the entries read */
  NSUInteger items;
  NSDictionary *namedDests;	/* NSData (name tree key) -> destination */
}
- (instancetype) initWithFile: (PVPDFFile *)f;
- (NSArray *) itemsFrom: (id)first depth: (NSUInteger)depth;
@end

/* Titles are shown on one line: line breaks and other control characters
   some producers leave in them become spaces. */
static NSString *
PVCleanTitle (NSString *s)
{
  NSCharacterSet *breaks = [NSCharacterSet controlCharacterSet];
  NSArray *parts = [s componentsSeparatedByCharactersInSet: breaks];
  NSMutableArray *kept = [NSMutableArray array];

  for (NSString *p in parts)
    {
      NSString *t = [p stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceCharacterSet]];

      if ([t length] > 0)
        {
          [kept addObject: t];
        }
    }
  return [kept componentsJoinedByString: @" "];
}

@implementation PVOutlineReader

- (instancetype) initWithFile: (PVPDFFile *)f
{
  if ((self = [super init]) != nil)
    {
      file = f;
      visited = [NSMutableSet set];
    }
  return self;
}

- (void) collectNames: (id)node into: (NSMutableDictionary *)names
                 seen: (NSMutableSet *)seen depth: (NSUInteger)depth
{
  NSDictionary *dict;
  NSArray *pairs, *kids;
  NSUInteger i;

  if (depth > PVNameTreeMaxDepth)
    {
      return;
    }
  if ([node isKindOfClass: [PVPDFRef class]])
    {
      NSNumber *n = @([(PVPDFRef *) node number]);

      if ([seen containsObject: n])
        {
          return;
        }
      [seen addObject: n];
    }
  dict = [file resolve: node];
  if (![dict isKindOfClass: [NSDictionary class]])
    {
      return;
    }
  pairs = [file resolve: dict[@"Names"]];
  if ([pairs isKindOfClass: [NSArray class]])
    {
      for (i = 0; i + 1 < [pairs count]; i += 2)
        {
          id key = [file resolve: pairs[i]];

          if ([key isKindOfClass: [PVPDFString class]]
              && names[[key data]] == nil)
            {
              names[[key data]] = pairs[i + 1];
            }
        }
    }
  kids = [file resolve: dict[@"Kids"]];
  if ([kids isKindOfClass: [NSArray class]])
    {
      for (id kid in kids)
        {
          [self collectNames: kid into: names seen: seen depth: depth + 1];
        }
    }
}

/* The destinations named in the catalog's /Names /Dests tree, read once
   and only for files whose outline uses names. */
- (NSDictionary *) namedDests
{
  if (namedDests == nil)
    {
      NSMutableDictionary *names = [NSMutableDictionary dictionary];
      NSDictionary *tree = [file resolve: [file catalog][@"Names"]];

      if ([tree isKindOfClass: [NSDictionary class]])
        {
          [self collectNames: tree[@"Dests"] into: names
                        seen: [NSMutableSet set] depth: 0];
        }
      namedDests = names;
    }
  return namedDests;
}

/* A name looks in the catalog's /Dests (PDF 1.1), a string in the name
   tree (PDF 1.2 and later). Producers mix the two up, so each falls
   back on the other. */
- (id) destinationNamed: (NSData *)key
{
  NSDictionary *old = [file resolve: [file catalog][@"Dests"]];
  NSString *name = [[NSString alloc] initWithData: key
                                         encoding: NSISOLatin1StringEncoding];
  id found = [self namedDests][key];

  if (found == nil && [old isKindOfClass: [NSDictionary class]])
    {
      found = old[name];
    }
  return found;
}

- (NSUInteger) pageOfDestination: (id)dest hops: (NSUInteger)hops
{
  if (hops > PVDestMaxHops)
    {
      return 0;
    }
  dest = [file resolve: dest];
  if ([dest isKindOfClass: [PVPDFName class]])
    {
      NSData *key = [[dest string] dataUsingEncoding:
                                     NSISOLatin1StringEncoding];

      return [self pageOfDestination: [self destinationNamed: key]
                                hops: hops + 1];
    }
  if ([dest isKindOfClass: [PVPDFString class]])
    {
      return [self pageOfDestination: [self destinationNamed: [dest data]]
                                hops: hops + 1];
    }
  /* What /Dests and the name tree hold may be { /D [...] }. */
  if ([dest isKindOfClass: [NSDictionary class]])
    {
      return [self pageOfDestination: dest[@"D"] hops: hops + 1];
    }
  if ([dest isKindOfClass: [NSArray class]] && [dest count] > 0)
    {
      id page = [dest objectAtIndex: 0];

      if ([page isKindOfClass: [PVPDFRef class]]
          && [[file pageObjectNumbers] containsObject:
                                         @([(PVPDFRef *) page number])])
        {
          return [(PVPDFRef *) page number];
        }
      /* A page number belongs in links to other files, but some
         producers write one for their own pages. */
      if ([page isKindOfClass: [NSNumber class]]
          && [page integerValue] >= 0
          && (NSUInteger) [page integerValue] < [file pageCount])
        {
          PVPDFPageInfo *info = [file pages][[page integerValue]];

          return [[info ref] number];
        }
    }
  return 0;
}

- (NSUInteger) pageOfEntry: (NSDictionary *)entry
{
  NSDictionary *action;

  if (entry[@"Dest"] != nil)
    {
      return [self pageOfDestination: entry[@"Dest"] hops: 0];
    }
  action = [file resolve: entry[@"A"]];
  if ([action isKindOfClass: [NSDictionary class]]
      && [PVPDFNameValue (action[@"S"]) isEqualToString: @"GoTo"])
    {
      return [self pageOfDestination: action[@"D"] hops: 0];
    }
  return 0;
}

- (NSArray *) itemsFrom: (id)next depth: (NSUInteger)depth
{
  NSMutableArray *list = [NSMutableArray array];

  if (depth > PVOutlineMaxDepth)
    {
      return list;
    }
  while (next != nil && items < PVOutlineMaxItems)
    {
      NSDictionary *entry;
      PVPDFOutlineItem *item;
      id title, count;

      /* Every entry is read once, whichever /Next or /First leads to it
         again. Entries written inline have no number to remember, but
         they can't point back at themselves either. */
      if ([next isKindOfClass: [PVPDFRef class]])
        {
          NSNumber *n = @([(PVPDFRef *) next number]);

          if ([visited containsObject: n])
            {
              break;
            }
          [visited addObject: n];
        }
      entry = [file resolve: next];
      if (![entry isKindOfClass: [NSDictionary class]])
        {
          break;
        }
      items++;
      item = [[PVPDFOutlineItem alloc] init];
      title = [file resolve: entry[@"Title"]];
      [item setTitle: [title isKindOfClass: [PVPDFString class]]
                       ? PVCleanTitle ([title text]) : @""];
      [item setPageObject: [self pageOfEntry: entry]];
      count = [file resolve: entry[@"Count"]];
      [item setOpen: [count isKindOfClass: [NSNumber class]]
                     && [count integerValue] > 0];
      [item setChildren: [self itemsFrom: entry[@"First"]
                                   depth: depth + 1]];
      [list addObject: item];
      next = entry[@"Next"];
    }
  return list;
}

@end

@implementation PVPDFOutlineItem

+ (NSArray *) outlineOfFile: (PVPDFFile *)file
{
  NSDictionary *root;

  if (file == nil || [file encrypted] || [file error] != nil)
    {
      return @[];
    }
  root = [file resolve: [file catalog][@"Outlines"]];
  if (![root isKindOfClass: [NSDictionary class]])
    {
      return @[];
    }
  return [[[PVOutlineReader alloc] initWithFile: file]
           itemsFrom: root[@"First"] depth: 0];
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"%@ -> %lu %@", [self title],
                   (unsigned long) [self pageObject], [self children]];
}

@end
