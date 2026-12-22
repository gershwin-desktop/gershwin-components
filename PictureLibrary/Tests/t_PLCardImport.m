/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLCardImport.m - importing from a card: which files on it are
 * photos and videos, which photos the library has already, what is
 * chosen at first and what goes to the importer, the bottom bar's line,
 * a copy checked against its original, and the notice at the end.
 * Builds its card in a temporary folder.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLCardImport.h"
#import "PLPhoto.h"

static NSString *writeFile(NSString *path, NSString *text, NSDate *date)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath: [path stringByDeletingLastPathComponent] withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  [[text dataUsingEncoding: NSUTF8StringEncoding] writeToFile: path atomically: NO];
  [fm setAttributes: @{NSFileModificationDate: date} ofItemAtPath: path error: NULL];
  return path;
}

/* A file a picture reader takes for a JPEG: the start and end markers,
 * then TEXT. */
static NSString *writeJPEG(NSString *path, NSString *text, NSDate *date)
{
  static const uint8_t markers[4] = {0xFF, 0xD8, 0xFF, 0xD9};
  NSMutableData *d = [NSMutableData dataWithBytes: markers length: 4];
  [d appendData: [text dataUsingEncoding: NSUTF8StringEncoding]];
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  [d writeToFile: path atomically: NO];
  [[NSFileManager defaultManager] setAttributes: @{NSFileModificationDate: date} ofItemAtPath: path error: NULL];
  return path;
}

static NSArray *namesOf(NSArray *items)
{
  NSMutableArray *n = [NSMutableArray array];
  for (PLCardItem *i in items)
    {
      [n addObject: [i name]];
    }
  return n;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PLCardImport-%d", (int)getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: dir error: NULL];
  NSString *dcim = [dir stringByAppendingPathComponent: @"CARD/DCIM"];
  NSDate *day = [NSDate dateWithTimeIntervalSinceReferenceDate: 700000000];

  START_SET("what is on a card")
    PASS([PLCardContents isVideoFile: @"/x/MVI_0001.MOV"] && [PLCardContents isVideoFile: @"a.mp4"]
         && [PLCardContents isVideoFile: @"00001.MTS"], "camera videos are known");
    PASS(![PLCardContents isVideoFile: @"IMG_0001.JPG"], "a photo is no video");
    writeJPEG([dcim stringByAppendingPathComponent: @"101CANON/IMG_0010.JPG"], @"ten", day);
    writeJPEG([dcim stringByAppendingPathComponent: @"100CANON/IMG_0002.JPG"], @"two photo", day);
    writeJPEG([dcim stringByAppendingPathComponent: @"100CANON/IMG_0001.JPG"], @"one", day);
    writeFile([dcim stringByAppendingPathComponent: @"100CANON/MVI_0003.MOV"], @"a video", day);
    writeFile([dcim stringByAppendingPathComponent: @"100CANON/IMG_0001.CR2"], @"raw", day);
    writeFile([dcim stringByAppendingPathComponent: @"100CANON/._IMG_0001.JPG"], @"hidden", day);
    writeFile([dcim stringByAppendingPathComponent: @".thumbnails/IMG_0001.JPG"], @"hidden", day);
    NSArray *items = [PLCardContents itemsInFolder: dcim];
    PASS_EQUAL(namesOf(items), (@[@"IMG_0001.JPG", @"IMG_0002.JPG", @"MVI_0003.MOV", @"IMG_0010.JPG"]),
               "photos and videos folder by folder, hidden files and pictures the library cannot read left out");
    PLCardItem *video = [items count] == 4 ? items[2] : nil;
    PASS(video.video && ![video isNew], "a video is not imported");
    PASS([items count] == 4 && [items[1] fileSize] == 13, "the size of a file is known");
    PASS([[PLCardContents itemsInFolder: [dir stringByAppendingPathComponent: @"none"]] count] == 0,
         "a card that went has nothing");

    /* The library has IMG_0002.JPG as an import of it would have made it */
    PLPhoto *had = [[PLPhoto new] autorelease];
    had.originalName = @"IMG_0002.JPG";
    had.fileSize = 13;
    had.dateTaken = day;
    PLPhoto *other = [[PLPhoto new] autorelease];
    other.originalName = @"IMG_0010.JPG";
    other.fileSize = 99;
    other.dateTaken = day;
    [PLCardContents markItems: items known: [NSSet setWithObjects: [had duplicateKey], [other duplicateKey], nil]];
    PASS([(PLCardItem *)items[1] inLibrary] && ![items[1] isNew], "a photo in the library is marked");
    PASS(![(PLCardItem *)items[3] inLibrary], "one of the same name but another size is not");
    PASS_EQUAL([items[0] date], day, "without a camera date, the file's date is taken");

    NSIndexSet *chosen = [PLCardContents newIndexesOfItems: items];
    NSMutableIndexSet *expected = [NSMutableIndexSet indexSetWithIndex: 0];
    [expected addIndex: 3];
    PASS_EQUAL(chosen, expected, "the new photos are chosen at first");
    NSIndexSet *all = [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 4)];
    PASS_EQUAL(namesOf([PLCardContents itemsInFolder: dcim]), namesOf(items), "reading again gives the same");
    NSArray *paths = [PLCardContents pathsOfItems: items atIndexes: all];
    PASS([paths count] == 3 && ![paths containsObject: [video path]], "the importer gets photos only");
    PASS([PLCardContents videosLeftOfItems: items atIndexes: all] == 1, "a video chosen stays on the card");
    PASS([PLCardContents videosLeftOfItems: items atIndexes: chosen] == 0, "one not chosen is not counted");
    PASS([PLCardContents videosLeftOfItems: items atIndexes: nil] == 1,
         "Import All New counts every video on the card, none of which it takes");
    PASS_EQUAL([PLCardContents statusLineForItems: items selected: 2], @"4 items, 2 new, 2 selected",
               "the bar counts what is on the card");
    PASS_EQUAL([PLCardContents statusLineForItems: @[items[0]] selected: 0], @"1 item, 1 new",
               "one of each");
    PASS_EQUAL([PLCardContents eventNameAfterImport: @"Beach Day" imported: 3], @"",
               "the event name is cleared once photos came in, so the next import makes its own event");
    PASS_EQUAL([PLCardContents eventNameAfterImport: @"Beach Day" imported: 0], @"Beach Day",
               "and kept when nothing came in, to try again");
  END_SET("what is on a card")

  START_SET("photos that cannot be read")
    NSString *bad = [dir stringByAppendingPathComponent: @"BAD/DCIM/100CANON"];
    writeJPEG([bad stringByAppendingPathComponent: @"IMG_0001.JPG"], @"fine", day);
    writeFile([bad stringByAppendingPathComponent: @"IMG_0002.JPG"], @"", day);
    writeFile([bad stringByAppendingPathComponent: @"IMG_0003.JPG"], @"not a picture at all", day);
    NSArray *items = [PLCardContents itemsInFolder: [bad stringByDeletingLastPathComponent]];
    [PLCardContents markItems: items known: [NSSet set]];
    PASS([items count] == 3 && ![items[0] unreadable] && [items[1] unreadable] && [items[2] unreadable],
         "an empty file and one that is no picture cannot be read");
    PASS_EQUAL([PLCardContents newIndexesOfItems: items], [NSIndexSet indexSetWithIndex: 0],
               "they are neither new nor chosen, so Import All New does not fail on them again");
    PASS_EQUAL([PLCardContents statusLineForItems: items selected: 0], @"3 items, 1 new",
               "nor counted as new");
  END_SET("photos that cannot be read")

  START_SET("checking copies")
    uint64_t sum = 0;
    NSString *empty = writeFile([dir stringByAppendingPathComponent: @"empty"], @"", day);
    PASS([PLCopyCheck checksumOfFile: empty into: &sum] && sum == 0xcbf29ce484222325ULL,
         "the checksum of nothing is FNV-1a's start");
    NSString *a = writeFile([dir stringByAppendingPathComponent: @"a"], @"a", day);
    PASS([PLCopyCheck checksumOfFile: a into: &sum] && sum == 0xaf63dc4c8601ec8cULL, "and of one letter");
    PASS(![PLCopyCheck checksumOfFile: [dir stringByAppendingPathComponent: @"missing"] into: &sum],
         "a file that is not there has none");

    NSMutableString *big = [NSMutableString string];
    int i;
    for (i = 0; i < 200000; i++)
      {
        [big appendFormat: @"%d,", i];
      }
    NSString *original = writeFile([dir stringByAppendingPathComponent: @"original.jpg"], big, day);
    NSString *copy = [dir stringByAppendingPathComponent: @"copy.jpg"];
    [fm copyItemAtPath: original toPath: copy error: NULL];
    PASS([PLCopyCheck copyAtPath: copy matchesOriginal: original], "a good copy of a large file matches");
    NSMutableData *bad = [NSMutableData dataWithContentsOfFile: copy];
    ((char *)[bad mutableBytes])[[bad length] - 5] ^= 1;
    [bad writeToFile: copy atomically: NO];
    PASS(![PLCopyCheck copyAtPath: copy matchesOriginal: original], "one bit changed does not");
    [[bad subdataWithRange: NSMakeRange(0, 1000)] writeToFile: copy atomically: NO];
    PASS(![PLCopyCheck copyAtPath: copy matchesOriginal: original], "a short copy does not");
    [fm removeItemAtPath: copy error: NULL];
    PASS(![PLCopyCheck copyAtPath: copy matchesOriginal: original], "no copy does not");
    PASS([[NSData dataWithContentsOfFile: original] length] == [[big dataUsingEncoding: NSUTF8StringEncoding] length],
         "the original is left as it was");
  END_SET("checking copies")

  START_SET("copying from a card")
    NSString *from = writeFile([dir stringByAppendingPathComponent: @"card/P150.JPG"], @"photo data", day);
    NSString *to = [dir stringByAppendingPathComponent: @"lib/P150.JPG"];
    [fm createDirectoryAtPath: [to stringByDeletingLastPathComponent] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    PASS([PLCopyCheck copyFileAtPath: from toPath: to verify: YES] == PLCopyDone, "a photo is copied and checked");
    PASS([PLCopyCheck copyAtPath: to matchesOriginal: from], "the copy is the same");
    PASS_EQUAL([[fm attributesOfItemAtPath: to error: NULL] fileModificationDate], day, "and keeps its date");

    NSString *existing = writeFile([dir stringByAppendingPathComponent: @"lib/Other.JPG"], @"someone's", day);
    PASS([PLCopyCheck copyFileAtPath: from toPath: existing verify: YES] == PLCopyFailed,
         "a file already there is not written over");
    PASS_EQUAL([NSString stringWithContentsOfFile: existing encoding: NSUTF8StringEncoding error: NULL],
               @"someone's", "and is left as it was");

    /* A folder opens but cannot be read, as a card taken out halfway */
    NSString *broken = [dir stringByAppendingPathComponent: @"card/Gone.JPG"];
    [fm createDirectoryAtPath: broken withIntermediateDirectories: YES attributes: nil error: NULL];
    NSString *partial = [dir stringByAppendingPathComponent: @"lib/Gone.JPG"];
    PASS([PLCopyCheck copyFileAtPath: broken toPath: partial verify: YES] == PLCopyFailed,
         "a read that fails halfway fails the copy");
    PASS(![fm fileExistsAtPath: partial], "and leaves nothing behind");
    NSString *missing = [dir stringByAppendingPathComponent: @"lib/Missing.JPG"];
    PASS([PLCopyCheck copyFileAtPath: [dir stringByAppendingPathComponent: @"card/none.JPG"] toPath: missing
                              verify: NO] == PLCopyFailed && ![fm fileExistsAtPath: missing],
         "an original that went leaves nothing either");
  END_SET("copying from a card")

  START_SET("the notice")
    PLCardImportResult *r = [[PLCardImportResult new] autorelease];
    r.imported = 12;
    r.skipped = 3;
    PASS_EQUAL([r title], @"Import complete", "a good import says so");
    PASS_EQUAL([r message], @"12 photos were imported. 3 photos already in the library were skipped.",
               "with what came in and what was skipped");
    r.imported = 1;
    r.skipped = 0;
    PASS_EQUAL([r message], @"1 photo was imported.", "one photo");
    r.failed = @[@"/card/DCIM/100/IMG_1.JPG"];
    r.unverified = @[@"/card/DCIM/100/IMG_2.JPG", @"/card/DCIM/100/IMG_3.JPG"];
    r.videos = 2;
    PASS_EQUAL([r title], @"Some photos were not imported", "a failure is in the title");
    PASS([[r message] rangeOfString: @"1 file could not be read: IMG_1.JPG"].location != NSNotFound,
         "a file that could not be read is named");
    PASS([[r message] rangeOfString: @"2 copies did not match the card and were not kept: IMG_2.JPG, IMG_3.JPG"].location != NSNotFound,
         "copies that did not verify are named");
    PASS([[r message] rangeOfString: @"2 videos were left on the card"].location != NSNotFound,
         "videos are said to stay on the card");
    PASS([[r message] rangeOfString: @"The originals on the card were not changed."].location != NSNotFound,
         "and the card is untouched");
    r = [[PLCardImportResult new] autorelease];
    r.skipped = 4;
    PASS_EQUAL([r title], @"Nothing was imported", "all duplicates import nothing");
  END_SET("the notice")

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
