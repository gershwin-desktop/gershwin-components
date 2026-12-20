/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_ComicArchive.m - comic book archives: CBZ, CBR (RAR5), CB7, a ZIP named
 * .cbr, page order and filtering, ComicInfo title, damaged and page-less
 * files.  Headless.  Fixtures come from make_fixtures.py (run by the test). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ComicArchive.h"

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"t_ComicArchive-%d", (int)getpid()]];
  NSTask *t = [NSTask launchedTaskWithLaunchPath:@"/usr/bin/python3"
                                       arguments:@[ @"-I", @"make_fixtures.py", dir ]];
  [t waitUntilExit];
  PASS([t terminationStatus] == 0, "fixtures were made");

  NSArray *expected = @[ @"page1.png", @"page2.png", @"page10.png", @"spread.png" ];

  PASS([ComicArchive isComicPath:@"/x/a.CBZ"] && [ComicArchive isComicPath:@"a.cbr"]
       && [ComicArchive isComicPath:@"a.cb7"] && ![ComicArchive isComicPath:@"a.epub"],
       "comic extensions are recognized");
  PASS([ComicArchive isPageName:@"a/b.JPG"] && ![ComicArchive isPageName:@"__MACOSX/a.png"]
       && ![ComicArchive isPageName:@"x/.a.png"] && ![ComicArchive isPageName:@"Thumbs.db"],
       "only visible images are pages");

  PASS_EQUAL([ComicArchive titleForPath:@"/x/Roy_Rogers_Comics_009__1948.cbr"], @"Roy Rogers Comics 009 1948",
             "underscores become spaces, runs of them one");
  PASS_EQUAL([ComicArchive titleForPath:@"/x/  Batman  v2 .CBZ"], @"Batman v2", "spaces are trimmed and collapsed");
  PASS_EQUAL([ComicArchive titleForPath:@"/x/Spirou.cb7"], @"Spirou", "a plain name stays");

  for (NSString *name in @[ @"sample.cbz", @"sample.cbr", @"zipinside.cbr", @"sample.cb7" ])
    {
      NSError *err = nil;
      ComicArchive *c = [ComicArchive archiveAtPath:[dir stringByAppendingPathComponent:name] error:&err];
      PASS(c != nil, "%s opens", [name UTF8String]);
      NSArray *names = [[c pageNames] valueForKey:@"lastPathComponent"];
      PASS_EQUAL(names, expected, "%s: pages in natural order, no junk", [name UTF8String]);
      NSData *p = [c dataForPageAtIndex:2 error:&err];
      PASS(p != nil && [p length] > 8 && memcmp([p bytes], "\x89PNG", 4) == 0,
           "%s: a page's bytes are the image", [name UTF8String]);
      PASS([c dataForPageAtIndex:99 error:&err] == nil && err != nil, "%s: no such page", [name UTF8String]);
      if ([name hasPrefix:@"sample.cb"] && ![name isEqualToString:@"sample.cb7"])
        {
          PASS_EQUAL([c title], @"Test Issue", "%s: title from ComicInfo.xml", [name UTF8String]);
        }
    }

  {
    ComicArchive *a = [ComicArchive archiveAtPath:[dir stringByAppendingPathComponent:@"sample.cbz"] error:NULL];
    ComicArchive *b = [ComicArchive archiveAtPath:[dir stringByAppendingPathComponent:@"sample.cbr"] error:NULL];
    PASS_EQUAL([a dataForPageAtIndex:3 error:NULL], [b dataForPageAtIndex:3 error:NULL],
               "the same page reads identically from ZIP and RAR");
    PASS_EQUAL([a dataForPageAtIndex:0 error:NULL], [a dataForPageAtIndex:0 error:NULL], "cached read matches");
  }

  {
    NSError *err = nil;
    PASS([ComicArchive archiveAtPath:[dir stringByAppendingPathComponent:@"empty.cbz"] error:&err] == nil
         && err != nil, "an archive without images is refused");
    err = nil;
    PASS([ComicArchive archiveAtPath:[dir stringByAppendingPathComponent:@"garbage.cbz"] error:&err] == nil
         && err != nil, "a file that is no archive is refused");
    err = nil;
    PASS([ComicArchive archiveAtPath:[dir stringByAppendingPathComponent:@"missing.cbz"] error:&err] == nil
         && err != nil, "a missing file is refused");
  }

  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  [pool release];
  return 0;
}
