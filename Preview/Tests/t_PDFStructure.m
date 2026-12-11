/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PDFStructure.m - reading a PDF's structure: objects, classic xref
 * tables, incremental updates, cross-reference and object streams,
 * damaged files, inherited page attributes and encryption.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PVPDFFile.h"
#import "PVPDFObjects.h"
#import "PVPDFParser.h"
#import "PVPDFWriter.h"
#import "PVTestPDFs.h"

static id
parse (NSString *s)
{
  NSData *d = [s dataUsingEncoding: NSISOLatin1StringEncoding];
  PVPDFParser *p = [[[PVPDFParser alloc] initWithData: d] autorelease];

  return [p parseObject];
}

static NSString *
written (id object)
{
  return [[[NSString alloc] initWithData: [PVPDFWriter serialize: object]
                                encoding: NSISOLatin1StringEncoding]
           autorelease];
}

/* The widths of the file's pages, which say which page each is. */
static NSString *
widths (PVPDFFile *f)
{
  NSMutableArray *w = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [f pageCount]; i++)
    {
      NSArray *box = [f resolve: [[f pages][i] mediaBox]];

      [w addObject: [NSString stringWithFormat: @"%d",
                              [[box objectAtIndex: 2] intValue]]];
    }
  return [w componentsJoinedByString: @","];
}

static NSString *
rotations (PVPDFFile *f)
{
  NSMutableArray *r = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [f pageCount]; i++)
    {
      [r addObject: [NSString stringWithFormat: @"%d",
                              [[f pages][i] rotation]]];
    }
  return [r componentsJoinedByString: @","];
}

int main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET ("objects")
    id o;

    o = parse (@"<< /Type /Page /A#20B 12 0 R /N -3 /R 0.5 /S (a\\(b\\)\\n) "
               @"/H <414> /K [true false null] >>");
    PASS ([o isKindOfClass: [NSDictionary class]], "a dictionary");
    PASS_EQUAL (PVPDFNameValue ([o objectForKey: @"Type"]), @"Page",
                "a name value");
    PASS_EQUAL ([o objectForKey: @"A B"],
                [PVPDFRef refWithNumber: 12 generation: 0],
                "#20 in a name and a reference");
    PASS ([[o objectForKey: @"N"] intValue] == -3
          && !PVPDFNumberIsReal ([o objectForKey: @"N"]), "an integer");
    PASS (PVPDFNumberIsReal ([o objectForKey: @"R"])
          && [[o objectForKey: @"R"] doubleValue] == 0.5, "a real");
    PASS_EQUAL ([[o objectForKey: @"S"] text], @"a(b)\n",
                "escapes in a literal string");
    PASS_EQUAL ([[o objectForKey: @"H"] data],
                [NSData dataWithBytes: "A@" length: 2],
                "an odd hex string ends in a zero");
    PASS ([[o objectForKey: @"K"] count] == 3
          && [[o objectForKey: @"K"] objectAtIndex: 2]
             == [PVPDFKeyword nullValue], "keywords in an array");
    PASS_EQUAL (written (parse (@"[1 2 R 0.25 /a#2Fb (x) <00ff>]")),
                @"[1 2 R 0.25 /a#2Fb (x) <00ff>]",
                "written as read");
    PASS_EQUAL (written ([NSNumber numberWithDouble: 1e-7]), @"0",
                "no exponent in a written real");
    PASS (parse (@"[1 2") == nil, "an unfinished array is an error");
    {
      NSMutableString *deep = [NSMutableString string];
      int i;

      for (i = 0; i < 10000; i++)
        {
          [deep appendString: @"["];
        }
      PASS (parse (deep) == nil, "deep nesting ends without a crash");
    }
    PASS_EQUAL ([[PVPDFString stringWithText: @"Grüße"] text],
                @"Grüße", "Latin-1 text round trip");
    PASS_EQUAL ([[PVPDFString stringWithText: @"日本"] text],
                @"日本", "UTF-16 text round trip");
  END_SET ("objects")

  START_SET ("classic xref table and inherited attributes")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestThreePages ()];

    PASS ([f error] == nil, "read without error");
    PASS (![f repaired], "not repaired");
    PASS (![f encrypted], "not encrypted");
    PASS ([f pageCount] == 3, "three pages");
    PASS_EQUAL (widths (f), @"200,210,230",
                "MediaBox inherited from each level of the tree");
    PASS_EQUAL (rotations (f), @"90,0,90",
                "Rotate inherited unless the page has its own");
    PASS ([[f pages][0] resources] != nil, "Resources inherited");
    PASS ([[f pageTreeNodeNumbers] count] == 2, "two page tree nodes");
    PASS_EQUAL ([f version], @"1.4", "version from the header");
    PASS_EQUAL ([[[f resolve: [[f trailer] objectForKey: @"Info"]]
                   objectForKey: @"Title"] text], @"Three pages",
                "document info");
  END_SET ("classic xref table and inherited attributes")

  START_SET ("incremental update")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestThreePagesUpdated ()];

    PASS ([f error] == nil && ![f repaired], "read through /Prev");
    PASS_EQUAL (rotations (f), @"90,180,90", "the update's page wins");
  END_SET ("incremental update")

  START_SET ("damaged xref")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestThreePagesDamaged ()];

    PASS ([f error] == nil, "read anyway");
    PASS ([f repaired], "by scanning for the objects");
    PASS_EQUAL (widths (f), @"200,210,230", "all pages found");
  END_SET ("damaged xref")

  START_SET ("cross-reference and object streams")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestObjectStreamPages ()];

    PASS ([f error] == nil && ![f repaired], "read without repair");
    PASS ([f pageCount] == 2, "two pages");
    PASS_EQUAL (widths (f), @"400,410", "page dictionaries from the stream");
    PASS_EQUAL ([f version], @"1.5", "version 1.5");
    PASS ([[f resolve: [[[f pages][0] dictionary] objectForKey: @"Contents"]]
            isKindOfClass: [PVPDFStream class]], "a content stream");
  END_SET ("cross-reference and object streams")

  START_SET ("encrypted")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestEncrypted ()];

    PASS ([f error] == nil && [f pageCount] == 1, "pages still read");
    PASS ([f encrypted], "seen as encrypted");
    PASS ([PVPDFWriter reasonFileCannotBeWritten: f] != nil,
          "and not written");
  END_SET ("encrypted")

  START_SET ("not a PDF")
    PVPDFFile *f = [PVPDFFile fileWithData:
                                [@"hello" dataUsingEncoding:
                                            NSASCIIStringEncoding]];
    PVPDFFile *g = [PVPDFFile fileWithData:
                                [@"%PDF-1.4\ngarbage" dataUsingEncoding:
                                                        NSASCIIStringEncoding]];

    PASS ([f error] != nil && [f pageCount] == 0, "no header, no pages");
    PASS ([g error] != nil && [g pageCount] == 0, "no objects, no pages");
  END_SET ("not a PDF")

  [arp release];
  return 0;
}
