/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_ComicCover.m - a comic's cover is its first page, and a comic added
 * while its file was still incomplete gets its cover once the file is whole.
 * Headless; the covers go to a private GNUstep user root. */

#import <Foundation/Foundation.h>
#include <unistd.h>
#import "Testing.h"
#import "LibraryBook.h"

int main(int argc, char **argv)
{
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"t_ComicCover-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
                                             attributes:nil error:NULL];
  /* Run again with the cover folder given as an argument, so the covers
   * never reach the user's own library */
  if (getenv("T_COMICCOVER_HOME") == NULL)
    {
      setenv("T_COMICCOVER_HOME", [dir fileSystemRepresentation], 1);
      NSString *covers = [dir stringByAppendingPathComponent:@"Covers"];
      char *args[] = { argv[0], "-BooksCoverDirectory", (char *)[covers fileSystemRepresentation], NULL };
      execv(argv[0], args);
      return 1;
    }
  dir = [NSString stringWithUTF8String:getenv("T_COMICCOVER_HOME")];
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  NSTask *t = [NSTask launchedTaskWithLaunchPath:@"/usr/bin/python3"
                                       arguments:@[ @"-I", @"make_fixtures.py", dir ]];
  [t waitUntilExit];
  NSString *full = [dir stringByAppendingPathComponent:@"sample.cbz"];
  NSData *whole = [NSData dataWithContentsOfFile:full];
  NSString *comic = [dir stringByAppendingPathComponent:@"Some_Comic_001.cbz"];

  /* Half a file, as when the download is still running */
  [[whole subdataWithRange:NSMakeRange(0, [whole length] / 2)] writeToFile:comic atomically:YES];
  LibraryBook *book = [[[LibraryBook alloc] initWithEpubPath:comic] autorelease];
  PASS([book isComic], "a .cbz is a comic");
  PASS([book.coverPath length] == 0, "an incomplete file has no cover");
  PASS([book needsCover], "and its cover is looked for again");
  PASS_EQUAL(book.title, @"Some Comic 001", "the title is the readable file name");

  [whole writeToFile:comic atomically:YES];
  [book refreshCover];
  PASS([book.coverPath length] > 0 && [[NSFileManager defaultManager] fileExistsAtPath:book.coverPath],
       "once the file is whole the first page is kept as the cover");
  PASS(![book needsCover], "and the cover is no longer looked for");
  PASS_EQUAL(book.title, @"Test Issue", "the title comes from the file's ComicInfo");
  NSData *cover = [NSData dataWithContentsOfFile:book.coverPath];
  PASS([cover length] > 8 && memcmp([cover bytes], "\x89PNG", 4) == 0, "the cover is the first page's image");
  PASS([book.coverPath hasPrefix:dir], "the cover goes to the folder given, not the user's library");

  LibraryBook *plain = [[[LibraryBook alloc] init] autorelease];
  plain.coverChecked = YES;
  PASS(![plain needsCover], "a book whose cover was looked for is left alone");
  plain.coverChecked = NO;
  PASS([plain needsCover], "a book whose cover was never looked for is not");

  [pool release];
  return 0;
}
