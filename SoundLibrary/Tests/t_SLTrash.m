/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLTrash.m - names in the trash, moving song files there and putting
 * them back.  Works in a scratch folder, never in the real trash. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLTrash.h"

static void touch(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:
    [path stringByDeletingLastPathComponent]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [text writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

static NSString *contents(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("names in the trash")
    NSSet *taken = [NSSet setWithObjects: @"Song.mp3", @"Song_copy.mp3", @"Notes", nil];
    BOOL (^isTaken)(NSString *) = ^BOOL(NSString *n) { return [taken containsObject: n]; };
    PASS_EQUAL(SLTrashNameFor(@"Other.mp3", isTaken), @"Other.mp3", "a free name is kept");
    PASS_EQUAL(SLTrashNameFor(@"Song.mp3", isTaken), @"Song_copy2.mp3",
               "the next free copy number is used, before the extension");
    PASS_EQUAL(SLTrashNameFor(@"Notes", isTaken), @"Notes_copy", "a name without extension");
    PASS_EQUAL(SLTrashNameFor(@"Live.flac", ^BOOL(NSString *n) { return [n isEqual: @"Live.flac"]; }),
               @"Live_copy.flac", "the first copy has no number");
  END_SET("names in the trash")

  START_SET("moving files to the trash and back")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_SLTrash-%d", (int)getpid()]];
    [fm removeItemAtPath: root error: NULL];
    NSString *trash = [root stringByAppendingPathComponent: @"Trash"];
    NSString *a = [root stringByAppendingPathComponent: @"Music/A/01 Song.wav"];
    NSString *b = [root stringByAppendingPathComponent: @"Music/B/01 Song.wav"];
    NSString *gone = [root stringByAppendingPathComponent: @"Music/C/gone.wav"];
    touch(a, @"a");
    touch(b, @"b");
    NSArray *paths = [NSArray arrayWithObjects: a, b, gone, a, nil];
    NSDictionary *moves = SLMoveFilesToTrash(paths, trash);
    PASS([moves count] == 2, "the files that exist move, once each");
    PASS([fm fileExistsAtPath: trash], "the trash folder is made");
    PASS(![fm fileExistsAtPath: a] && ![fm fileExistsAtPath: b], "the originals are gone");
    PASS_EQUAL([[moves objectForKey: a] lastPathComponent], @"01 Song.wav", "the first keeps its name");
    PASS_EQUAL([[moves objectForKey: b] lastPathComponent], @"01 Song_copy.wav",
               "the second, of the same name, becomes a copy");
    PASS_EQUAL(contents([moves objectForKey: b]), @"b", "each file keeps its contents");

    // The emptied album folder was tidied away meanwhile
    [fm removeItemAtPath: [a stringByDeletingLastPathComponent] error: NULL];
    NSArray *failed = SLPutBackFromTrash(moves);
    PASS([failed count] == 0, "everything goes back");
    PASS_EQUAL(contents(a), @"a", "a file goes back to its place, its folder made again");
    PASS_EQUAL(contents(b), @"b", "a renamed one goes back under its own name");

    NSDictionary *again = SLMoveFilesToTrash([NSArray arrayWithObject: a], trash);
    touch(a, @"new");
    failed = SLPutBackFromTrash(again);
    PASS([failed count] == 1 && [[failed lastObject] isEqual: a],
         "a file is not put back over one that took its place");
    PASS_EQUAL(contents(a), @"new", "and the new one is left alone");
    [fm removeItemAtPath: root error: NULL];
  END_SET("moving files to the trash and back")

  [arp release];
  return 0;
}
