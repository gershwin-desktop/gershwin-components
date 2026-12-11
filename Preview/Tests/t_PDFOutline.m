/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PDFOutline.m - reading a PDF's table of contents: titles, every kind
 * of destination, closed entries, and files whose outline loops.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PVPDFFile.h"
#import "PVPDFOutline.h"
#import "PVTestPDFs.h"

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET ("every kind of destination")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestOutline ()];
    NSArray *top = [PVPDFOutlineItem outlineOfFile: f];
    PVPDFOutlineItem *one, *two, *web;

    PASS ([f error] == nil && [f pageCount] == 3, "file read");
    PASS ([top count] == 3, "three top entries, the loop back ignored");
    one = [top objectAtIndex: 0];
    two = [top objectAtIndex: 1];
    web = [top objectAtIndex: 2];
    PASS_EQUAL ([one title], @"Chapter one", "line break made a space");
    PASS ([one pageObject] == 3, "array destination");
    PASS (![one open], "negative count: closed");
    PASS ([[one children] count] == 2, "two children");
    PASS ([[[one children] objectAtIndex: 0] pageObject] == 4,
          "string destination from the name tree");
    PASS ([[[one children] objectAtIndex: 1] pageObject] == 5,
          "GoTo action with a name from the catalog's /Dests");
    PASS_EQUAL ([two title], @"Kä", "UTF-16 title");
    PASS ([two pageObject] == 4, "page number destination");
    PASS ([two open], "positive count: open");
    PASS ([[two children] count] == 1
          && [[[two children] objectAtIndex: 0] pageObject] == 0,
          "missing page leads nowhere, its self loop read once");
    PASS_EQUAL ([web title], @"Web", "web link");
    PASS ([web pageObject] == 0 && [[web children] count] == 0,
          "web link leads nowhere");
  END_SET ("every kind of destination")

  START_SET ("simple outline")
    PVPDFFile *f = [PVPDFFile fileWithData: PVTestThreePages ()];
    NSArray *top = [PVPDFOutlineItem outlineOfFile: f];

    PASS ([top count] == 1, "one entry");
    PASS_EQUAL ([[top lastObject] title], @"Third", "its title");
    PASS ([[top lastObject] pageObject] == 7, "goes to the third page");
  END_SET ("simple outline")

  START_SET ("no outline")
    PASS ([[PVPDFOutlineItem outlineOfFile:
             [PVPDFFile fileWithData: PVTestObjectStreamPages ()]]
            count] == 0, "a file without one");
    PASS ([[PVPDFOutlineItem outlineOfFile:
             [PVPDFFile fileWithData: PVTestEncrypted ()]] count] == 0,
          "an encrypted file");
    PASS ([[PVPDFOutlineItem outlineOfFile: nil] count] == 0, "no file");
  END_SET ("no outline")

  [arp release];
  return 0;
}
