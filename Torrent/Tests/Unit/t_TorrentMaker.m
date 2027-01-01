/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TorrentMaker.h"
#import "TorrentMetainfo.h"

static NSString *Write(NSString *directory, NSString *name, NSUInteger length)
{
  NSString *path = [directory stringByAppendingPathComponent: name];
  [[NSMutableData dataWithLength: length] writeToFile: path atomically: YES];
  return path;
}

/* The completion arrives on the main thread, so the run loop must run. */
static NSString *Make(TorrentMaker *maker, NSString *path)
{
  __block BOOL done = NO;
  __block NSString *failure = nil;
  [maker writeToFile: path completion: ^(NSString *errorText) {
    failure = [errorText copy];
    done = YES;
  }];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 30];
  while (!done && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  return done ? failure : @"timed out";
}

int main(void)
{
  @autoreleasepool
    {
      NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [[NSProcessInfo processInfo] globallyUniqueString]];
      NSString *source = [base stringByAppendingPathComponent: @"Album"];
      [[NSFileManager defaultManager] createDirectoryAtPath: source withIntermediateDirectories: YES
                                                 attributes: nil error: NULL];
      Write(source, @"one.bin", 100000);
      Write(source, @"two.bin", 5000);

      TorrentMaker *maker = [[TorrentMaker alloc] initWithSource: source];
      PASS(maker.fileCount == 2 && maker.totalSize == 105000, "the folder is scanned");
      maker.pieceSize = 32768;
      PASS(maker.pieceCount == 4, "the piece count follows the piece size");

      maker.trackers = @"http://tracker.example.com/announce";
      maker.comment = @"A comment";
      maker.source = @"here";
      maker.isPrivate = YES;
      NSString *written = [base stringByAppendingPathComponent: @"Album.torrent"];
      PASS(Make(maker, written) == nil, "the torrent file is written");

      NSData *data = [NSData dataWithContentsOfFile: written];
      TorrentMetainfo *metainfo = data != nil ? [TorrentMetainfo metainfoWithData: data] : nil;
      PASS_EQUAL(metainfo.name, @"Album", "its name is the folder's");
      PASS(metainfo.files.count == 2 && metainfo.totalSize == 105000, "it lists both files");
      PASS_EQUAL(metainfo.comment, @"A comment", "it carries the comment");

      TorrentMaker *bad = [[TorrentMaker alloc] initWithSource: source];
      bad.trackers = @"not an address";
      PASS(Make(bad, written) != nil, "an invalid tracker is reported");

      [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
    }
  return 0;
}
