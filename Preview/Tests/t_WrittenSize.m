/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_WrittenSize.m - what a written PDF carries: only the resources the
 * kept pages use, uncompressed streams deflated, object streams and a
 * cross-reference stream from PDF 1.5 on and a classic table before.
 * Every file written is read back and opened with Poppler.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PVPDFFile.h"
#import "PVPDFObjects.h"
#import "PVPDFWriter.h"
#import "PVPageList.h"
#import "PVPoppler.h"
#import "PVTestPDFs.h"

/* The /BaseFont of every font in the file, and how many pictures. */
static NSString *
fontsOf (PVPDFFile *f, int *images)
{
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  *images = 0;
  for (i = 1; i < [f objectCount]; i++)
    {
      id o = [f objectForNumber: i];
      NSDictionary *d = [o isKindOfClass: [PVPDFStream class]]
        ? [o dictionary] : o;

      if (![d isKindOfClass: [NSDictionary class]])
        {
          continue;
        }
      if ([PVPDFNameValue ([d objectForKey: @"Subtype"])
            isEqualToString: @"Image"])
        {
          (*images)++;
        }
      if ([d objectForKey: @"BaseFont"] != nil)
        {
          [names addObject: PVPDFNameValue ([d objectForKey: @"BaseFont"])];
        }
    }
  return [[names sortedArrayUsingSelector: @selector(compare:)]
           componentsJoinedByString: @","];
}

static int
popplerPages (NSData *data, NSString *name)
{
  int locked = 0, n;
  PVPDF *pdf = PVPDFOpen ([PVTestWrite (data, name)
                            fileSystemRepresentation], &locked);

  if (pdf == NULL)
    {
      return -1;
    }
  n = PVPDFPageCount (pdf);
  PVPDFClose (pdf);
  return n;
}

static BOOL
contains (NSData *data, const char *text)
{
  NSData *t = [NSData dataWithBytes: text length: strlen (text)];

  return [data rangeOfData: t options: 0
                     range: NSMakeRange (0, [data length])].location
    != NSNotFound;
}

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  PVPDFFile *shared = [PVPDFFile fileWithData: PVTestSharedResources ()];
  NSArray *both = [PVPageList pagesOfFile: shared count: 2];

  START_SET ("only what the kept pages use")
    NSData *first = [PVPDFWriter dataWithPages:
                                   [NSArray arrayWithObject:
                                              [both objectAtIndex: 0]]
                                       primary: shared error: NULL];
    NSData *second = [PVPDFWriter dataWithPages:
                                    [NSArray arrayWithObject:
                                               [both objectAtIndex: 1]]
                                        primary: shared error: NULL];
    NSData *all = [PVPDFWriter dataWithPages: both primary: shared
                                       error: NULL];
    PVPDFFile *f = [PVPDFFile fileWithData: first];
    PVPDFFile *g = [PVPDFFile fileWithData: second];
    PVPDFFile *h = [PVPDFFile fileWithData: all];
    int images = 0;

    PASS ([shared error] == nil && [shared pageCount] == 2, "fixture read");
    PASS_EQUAL (fontsOf (f, &images), @"First,Third",
                "page 1: its font and the one its form uses");
    PASS (images == 0, "page 1: not page 2's picture");
    PASS_EQUAL (fontsOf (g, &images), @"Second", "page 2: its font");
    PASS (images == 1, "page 2: its picture");
    PASS_EQUAL (fontsOf (h, &images), @"First,Second,Third",
                "both pages: every font once");
    PASS (images == 1, "both pages: the picture once");
    PASS ([first length] < [all length] && [second length] < [all length],
          "a page alone is smaller than both");
    PASS (popplerPages (first, @"first.pdf") == 1
          && popplerPages (second, @"second.pdf") == 1
          && popplerPages (all, @"both.pdf") == 2, "Poppler opens them");
  END_SET ("only what the kept pages use")

  START_SET ("compression")
    NSData *all = [PVPDFWriter dataWithPages: both primary: shared
                                       error: NULL];
    PVPDFFile *f = [PVPDFFile fileWithData: all];
    PVPDFStream *content = [f resolve: [[[f pages][0] dictionary]
                                          objectForKey: @"Contents"]];
    PVPDFStream *old = [shared resolve: [[[shared pages][0] dictionary]
                                           objectForKey: @"Contents"]];

    PASS ([content isKindOfClass: [PVPDFStream class]], "a content stream");
    PASS_EQUAL (PVPDFNameValue ([[content dictionary]
                                  objectForKey: @"Filter"]), @"FlateDecode",
                "deflated");
    PASS ([[content rawData] length] < [[old rawData] length],
          "smaller than it was");
    PASS_EQUAL ([content decodedData], [old rawData], "the same content");
    PASS (contains (all, "\nxref\n") && !contains (all, "/ObjStm"),
          "PDF 1.4: a classic cross-reference table");
    PASS (![f repaired], "read without repair");
  END_SET ("compression")

  START_SET ("object streams from PDF 1.5")
    PVPDFFile *packed = [PVPDFFile fileWithData: PVTestObjectStreamPages ()];
    NSData *all = [PVPDFWriter dataWithPages:
                                 [PVPageList pagesOfFile: packed count: 2]
                                     primary: packed error: NULL];
    PVPDFFile *f = [PVPDFFile fileWithData: all];

    PASS (contains (all, "/ObjStm") && contains (all, "/XRef")
          && !contains (all, "\nxref\n"),
          "object streams and a cross-reference stream");
    PASS ([f error] == nil && ![f repaired] && [f pageCount] == 2,
          "read back without repair");
    PASS ([[f catalog] objectForKey: @"Pages"] != nil, "catalog from a stream");
    PASS (popplerPages (all, @"packed.pdf") == 2, "Poppler opens it");
  END_SET ("object streams from PDF 1.5")

  [arp release];
  return 0;
}
