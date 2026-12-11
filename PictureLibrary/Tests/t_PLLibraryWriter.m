/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLLibraryWriter.m - changes written in the background: a burst of
 * changes waits and becomes one transaction, nothing is written while
 * nothing changes, and finishing writes what is left.  Headless; runs
 * the run loop for the writer's timer. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLLibraryWriter.h"
#import "PLDatabase.h"
#import "PLLibrary.h"
#import "PLPhoto.h"

static void runFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void waitForWrites(PLLibraryWriter *w, NSUInteger count)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5];
  while ([w writeCount] < count && [limit timeIntervalSinceNow] > 0)
    {
      runFor(0.02);
    }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PLLibraryWriter-%d", (int)getpid()]];
  NSString *path = [dir stringByAppendingPathComponent: @"Library.sqlite"];

  START_SET("writer")
    PLDatabase *db = [PLDatabase databaseAtPath: path error: NULL];
    PLLibrary *lib = [db readLibrary: NULL];
    PLLibraryWriter *w = [[[PLLibraryWriter alloc] initWithLibrary: lib database: db] autorelease];
    w.delay = 0.2;
    NSMutableArray *photos = [NSMutableArray array];
    int i;
    for (i = 0; i < 50; i++)
      {
        PLPhoto *p = [[PLPhoto new] autorelease];
        p.originalName = [NSString stringWithFormat: @"%d.jpg", i];
        p.path = p.originalName;
        [photos addObject: p];
      }
    [lib importPhotos: photos date: [NSDate date] split: PLEventSplitDay];
    PASS([w writeCount] == 0, "a change is not written at once");
    for (i = 0; i < 50; i++)
      {
        [lib setRating: i % 6 ofPhotos: @[photos[i]]];
      }
    runFor(0.05);
    PASS([w writeCount] == 0, "more changes join the wait");
    waitForWrites(w, 1);
    PASS([w writeCount] == 1, "then they are written together");
    runFor(0.4);
    PASS([w writeCount] == 1, "nothing changed, nothing written");
    [lib setRating: 5 ofPhotos: @[photos[0]]];
    [w finishWriting];
    PASS([w writeCount] == 2, "finishing writes what is left at once");
    [w stop];

    PLDatabase *again = [PLDatabase databaseAtPath: path error: NULL];
    PLLibrary *read = [again readLibrary: NULL];
    PASS([[read photos] count] == 50, "every photo was written");
    PASS([read photoWithID: [photos[0] photoID]].rating == 5
         && [read photoWithID: [photos[7] photoID]].rating == 1, "with its last rating");
    [again close];
    [db close];
  END_SET("writer")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
