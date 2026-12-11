/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PageOperations.m - moving, turning, deleting, copying and inserting
 * pages, and writing the result: after each operation the written file
 * is read back for its page count, order and rotation, and opened with
 * Poppler, which must see the same.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PVPDFFile.h"
#import "PVPDFObjects.h"
#import "PVPDFWriter.h"
#import "PVPageList.h"
#import "PVPoppler.h"
#import "PVTestPDFs.h"

static PVPDFFile *
reread (NSData *data)
{
  return data != nil ? [PVPDFFile fileWithData: data] : nil;
}

/* "width/rotation" of each page, from the file's structure. */
static NSString *
layout (PVPDFFile *f)
{
  NSMutableArray *w = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [f pageCount]; i++)
    {
      NSArray *box = [f resolve: [[f pages][i] mediaBox]];

      [w addObject: [NSString stringWithFormat: @"%d/%d",
                              [[box objectAtIndex: 2] intValue],
                              [[f pages][i] rotation]]];
    }
  return [w componentsJoinedByString: @","];
}

/* The same as Poppler shows it: "width x height" turned. */
static NSString *
popplerLayout (NSData *data, NSString *name)
{
  NSString *path = PVTestWrite (data, name);
  int locked = 0, i;
  PVPDF *pdf = PVPDFOpen ([path fileSystemRepresentation], &locked);
  NSMutableArray *w = [NSMutableArray array];

  if (pdf == NULL)
    {
      return @"(Poppler can't open it)";
    }
  for (i = 0; i < PVPDFPageCount (pdf); i++)
    {
      double width, height;

      PVPDFPageSize (pdf, i, &width, &height);
      [w addObject: [NSString stringWithFormat: @"%.0fx%.0f", width,
                              height]];
    }
  PVPDFClose (pdf);
  return [w componentsJoinedByString: @","];
}

static NSData *
writePages (NSArray *pages, PVPDFFile *primary)
{
  return [PVPDFWriter dataWithPages: pages primary: primary error: NULL];
}

int main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  PVPDFFile *three = [PVPDFFile fileWithData: PVTestThreePages ()];
  PVPDFFile *packed = [PVPDFFile fileWithData: PVTestObjectStreamPages ()];
  NSArray *pages = [PVPageList pagesOfFile: three count: [three pageCount]];

  START_SET ("the list operations")
    NSIndexSet *moved = nil;
    NSArray *p;

    p = [PVPageList pages: pages
            movingIndexes: [NSIndexSet indexSetWithIndex: 2]
                   before: 0
               newIndexes: &moved];
    PASS ([p[0] index] == 2 && [p[1] index] == 0 && [p[2] index] == 1,
          "last page moved to the front");
    PASS ([moved isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 0]],
          "and selected there");
    p = [PVPageList pages: pages
            movingIndexes: [NSIndexSet indexSetWithIndexesInRange:
                                         NSMakeRange (0, 2)]
                   before: 3
               newIndexes: &moved];
    PASS ([p[0] index] == 2 && [p[1] index] == 0 && [p[2] index] == 1,
          "first two moved to the end");
    PASS ([moved isEqualToIndexSet:
                   [NSIndexSet indexSetWithIndexesInRange:
                                 NSMakeRange (1, 2)]], "and selected there");
    p = [PVPageList pages: pages
            movingIndexes: [NSIndexSet indexSetWithIndex: 1]
                   before: 1
               newIndexes: &moved];
    PASS_EQUAL (p, pages, "moving a page before itself changes nothing");
    p = [PVPageList pages: pages
           turningIndexes: [NSIndexSet indexSetWithIndex: 1] by: -1];
    PASS ([p[1] quarters] == 3 && [p[0] quarters] == 0,
          "turning left is three quarters right");
    p = [PVPageList pages: p
           turningIndexes: [NSIndexSet indexSetWithIndex: 1] by: 1];
    PASS ([p[1] quarters] == 0, "and back");
    p = [PVPageList pages: pages
          removingIndexes: [NSIndexSet indexSetWithIndex: 0]];
    PASS ([p count] == 2 && [p[0] index] == 1, "removed");
    PASS ([pages count] == 3, "the old list is unchanged (undo keeps it)");
    p = [PVPageList pages: pages
                inserting: [PVPageList pagesOfFile: packed count: 2]
                  atIndex: 1
               newIndexes: &moved];
    PASS ([p count] == 5 && [p[1] file] == packed && [p[3] file] == three,
          "inserted from another file");
  END_SET ("the list operations")

  START_SET ("writing every page")
    NSData *d = writePages (pages, three);
    PVPDFFile *f = reread (d);

    PASS (d != nil && [f error] == nil && ![f repaired],
          "a sound file is written");
    PASS_EQUAL (layout (f), @"200/90,210/0,230/90",
                "same pages, inherited attributes made their own");
    PASS_EQUAL (popplerLayout (d, @"all.pdf"), @"300x200,210x300,300x230",
                "Poppler sees them turned the same");
    PASS ([[f catalog] objectForKey: @"Outlines"] != nil, "outline kept");
    PASS ([[f catalog] objectForKey: @"PageLabels"] == nil,
          "page labels dropped");
    PASS_EQUAL ([[[f resolve: [[f trailer] objectForKey: @"Info"]]
                   objectForKey: @"Title"] text], @"Three pages",
                "document info kept");
    {
      NSArray *annots = [f resolve: [[[f pages][0] dictionary]
                                      objectForKey: @"Annots"]];
      NSDictionary *link = [f resolve: [annots objectAtIndex: 0]];
      NSArray *dest = [link objectForKey: @"Dest"];

      PASS ([[dest objectAtIndex: 0] isEqual: [[f pages][1] ref]],
            "a link to page 2 leads to the new page 2");
      PASS ([[link objectForKey: @"P"] isEqual: [[f pages][0] ref]],
            "the link's page is its new page");
    }
  END_SET ("writing every page")

  START_SET ("move")
    NSArray *p = [PVPageList pages: pages
                     movingIndexes: [NSIndexSet indexSetWithIndex: 2]
                            before: 0
                        newIndexes: NULL];
    NSData *d = writePages (p, three);

    PASS_EQUAL (layout (reread (d)), @"230/90,200/90,210/0",
                "page 3 first");
    PASS_EQUAL (popplerLayout (d, @"move.pdf"), @"300x230,300x200,210x300",
                "Poppler agrees");
  END_SET ("move")

  START_SET ("rotate")
    NSMutableIndexSet *both = [NSMutableIndexSet indexSetWithIndex: 0];
    NSArray *p;
    NSData *d;

    [both addIndex: 1];
    p = [PVPageList pages: pages turningIndexes: both by: 1];
    d = writePages (p, three);
    PASS_EQUAL (layout (reread (d)), @"200/180,210/90,230/90",
                "two pages turned right");
    PASS_EQUAL (popplerLayout (d, @"right.pdf"), @"200x300,300x210,300x230",
                "Poppler agrees");
    p = [PVPageList pages: pages
           turningIndexes: [NSIndexSet indexSetWithIndex: 0] by: -1];
    d = writePages (p, three);
    PASS_EQUAL (layout (reread (d)), @"200/0,210/0,230/90",
                "page 1 turned left");
  END_SET ("rotate")

  START_SET ("delete")
    NSArray *p = [PVPageList pages: pages
                   removingIndexes: [NSIndexSet indexSetWithIndex: 1]];
    NSData *d = writePages (p, three);
    PVPDFFile *f = reread (d);
    NSArray *annots = [f resolve: [[[f pages][0] dictionary]
                                    objectForKey: @"Annots"]];
    NSDictionary *link = [f resolve: [annots objectAtIndex: 0]];

    PASS_EQUAL (layout (f), @"200/90,230/90", "page 2 gone");
    PASS_EQUAL (popplerLayout (d, @"delete.pdf"), @"300x200,300x230",
                "Poppler agrees");
    PASS ([[link objectForKey: @"Dest"] objectAtIndex: 0]
          == [PVPDFKeyword nullValue],
          "a link to the deleted page leads nowhere");
    PASS ([d length] < [writePages (pages, three) length],
          "its content is not in the file");
    PASS ([PVPDFWriter dataWithPages: [NSArray array] primary: three
                               error: NULL] == nil,
          "deleting every page can't be written");
  END_SET ("delete")

  START_SET ("copy and paste between files")
    NSArray *fromPacked = [PVPageList pagesOfFile: packed count: 2];
    NSData *clip = writePages ([PVPageList pages: fromPacked
                                  atIndexes: [NSIndexSet indexSetWithIndex: 1]],
                          packed);
    PVPDFFile *clipFile = reread (clip);
    NSArray *p;
    NSData *d;

    PASS_EQUAL (layout (clipFile), @"410/0",
                "the copied page as a PDF of its own");
    p = [PVPageList pages: pages
                inserting: [PVPageList pagesOfFile: clipFile count: 1]
                  atIndex: 1
               newIndexes: NULL];
    d = writePages (p, three);
    PASS_EQUAL (layout (reread (d)), @"200/90,410/0,210/0,230/90",
                "pasted after page 1");
    PASS_EQUAL (popplerLayout (d, @"paste.pdf"),
                @"300x200,410x500,210x300,300x230", "Poppler agrees");
    p = [PVPageList pages: pages
                inserting: fromPacked
                  atIndex: 3
               newIndexes: NULL];
    d = writePages (p, three);
    PASS_EQUAL (layout (reread (d)), @"200/90,210/0,230/90,400/0,410/0",
                "pages from an object stream file appended");
    PASS_EQUAL (popplerLayout (d, @"append.pdf"),
                @"300x200,210x300,300x230,400x500,410x500", "Poppler agrees");
  END_SET ("copy and paste between files")

  START_SET ("the same page twice")
    NSArray *p = [PVPageList pages: pages
                         inserting: [NSArray arrayWithObject: pages[0]]
                           atIndex: 3
                        newIndexes: NULL];
    NSData *d = writePages (p, three);
    PVPDFFile *f = reread (d);

    PASS_EQUAL (layout (f), @"200/90,210/0,230/90,200/90", "four pages");
    PASS ([[[f pages][0] dictionary] objectForKey: @"Annots"] != nil
          && [[[f pages][3] dictionary] objectForKey: @"Annots"] == nil,
          "the annotation stays with the first copy");
    PASS_EQUAL (popplerLayout (d, @"twice.pdf"),
                @"300x200,210x300,300x230,300x200", "Poppler agrees");
  END_SET ("the same page twice")

  START_SET ("a written file written again")
    NSData *once = writePages (pages, three);
    PVPDFFile *f = reread (once);
    NSArray *p = [PVPageList pages: [PVPageList pagesOfFile: f count: 3]
                    turningIndexes: [NSIndexSet indexSetWithIndex: 2] by: 2];
    NSData *twice = writePages (p, f);

    PASS_EQUAL (layout (reread (twice)), @"200/90,210/0,230/270",
                "rewritten and turned");
  END_SET ("a written file written again")

  START_SET ("damaged and encrypted files")
    PVPDFFile *damaged = [PVPDFFile fileWithData: PVTestThreePagesDamaged ()];
    PVPDFFile *locked = [PVPDFFile fileWithData: PVTestEncrypted ()];
    NSError *error = nil;
    NSData *d;

    d = writePages ([PVPageList pagesOfFile: damaged count: 3], damaged);
    PASS_EQUAL (layout (reread (d)), @"200/90,210/0,230/90",
                "a repaired file's pages are written soundly");
    PASS ([reread (d) repaired] == NO, "and the result needs no repair");
    d = [PVPDFWriter dataWithPages: [PVPageList pagesOfFile: locked count: 1]
                           primary: locked
                             error: &error];
    PASS (d == nil && error != nil, "an encrypted file's pages are refused");
  END_SET ("damaged and encrypted files")

  [arp release];
  return 0;
}
