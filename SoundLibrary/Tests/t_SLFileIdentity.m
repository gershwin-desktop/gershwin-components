/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLFileIdentity.m - finding a song's file after it moved: the same
 * inode first, then the one file of the same size, duration and tags,
 * nothing when it is not clear; the folders searched and the bounded
 * scan, on made-up records and a real folder.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLFileIdentity.h"
#import "SLTrack.h"

static SLFileRecord *record(NSString *path, unsigned long long device, unsigned long long inode,
                            long long size, NSTimeInterval modified)
{
  SLFileRecord *r = [[SLFileRecord new] autorelease];
  r.path = path;
  r.device = device;
  r.inode = inode;
  r.size = size;
  r.modified = modified;
  return r;
}

static SLFileRecord *tagged(SLFileRecord *r, NSInteger duration, NSString *name,
                            NSString *artist, NSString *album)
{
  r.tagsRead = YES;
  r.duration = duration;
  r.name = name;
  r.artist = artist;
  r.album = album;
  return r;
}

static NSString *tempDir(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"sl-id-%d-%@", (int)getpid(), name]];
}

static void touch(NSString *path, NSString *content)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  [content writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("same inode")
    SLFileRecord *wanted = tagged(record(@"/m/a.mp3", 1, 100, 5000, 10), 1000, @"A", @"X", @"Y");
    SLFileRecord *moved = record(@"/m/new/a.mp3", 1, 100, 5000, 10);
    SLFileRecord *other = record(@"/m/b.mp3", 1, 101, 5000, 10);
    PASS(SLMatchMovedFile(wanted, @[other, moved], nil) == moved,
         "a file with the same inode on the same device is the song's");
    PASS(SLMatchMovedFile(wanted, @[record(@"/n/a.mp3", 2, 100, 5000, 10)], nil) == nil,
         "the same inode on another device is another file");
    SLFileRecord *edited = record(@"/m/c.mp3", 1, 100, 5100, 10);
    PASS(SLMatchMovedFile(wanted, @[edited], nil) == edited,
         "a moved file whose tags were written since keeps its time or its size");
    PASS(SLMatchMovedFile(wanted, @[record(@"/m/d.mp3", 1, 100, 9999, 99)], nil) == nil,
         "an inode reused by a file of another size and time is not it");
    PASS(SLMatchMovedFile(wanted, @[moved, record(@"/m/link.mp3", 1, 100, 5000, 10)], nil) == nil,
         "two hard links leave the choice to the listener");
  END_SET("same inode")

  START_SET("same size, duration and tags")
    SLFileRecord *wanted = tagged(record(@"/m/a.mp3", 1, 100, 5000, 10), 200000, @"A", @"X", @"Y");
    SLFileRecord *copy = tagged(record(@"/disk/a.mp3", 7, 555, 5000, 20), 200400, @"A", @"X", @"Y");
    SLFileRecord *differentTags = tagged(record(@"/disk/b.mp3", 7, 556, 5000, 20), 200000,
                                         @"B", @"X", @"Y");
    SLFileRecord *differentSize = tagged(record(@"/disk/c.mp3", 7, 557, 5001, 20), 200000,
                                         @"A", @"X", @"Y");
    PASS(SLMatchMovedFile(wanted, @[differentTags, differentSize, copy], nil) == copy,
         "a copy elsewhere is found by its size, duration and tags");
    SLFileRecord *longer = tagged(record(@"/disk/d.mp3", 7, 558, 5000, 20), 260000, @"A", @"X", @"Y");
    PASS(SLMatchMovedFile(wanted, @[longer], nil) == nil, "a different duration is another song");
    SLFileRecord *twin = tagged(record(@"/disk2/a.mp3", 8, 9, 5000, 20), 200000, @"A", @"X", @"Y");
    PASS(SLMatchMovedFile(wanted, @[copy, twin], nil) == nil,
         "two copies leave the choice to the listener");
    SLFileRecord *untagged = tagged(record(@"/m/u.mp3", 0, 0, 5000, 0), 0, nil, nil, nil);
    PASS(SLMatchMovedFile(untagged, @[tagged(record(@"/x/u.mp3", 1, 2, 5000, 0), 0, @"", nil, nil)],
                          nil) == nil,
         "a size alone, without duration or name, matches nothing");

    __block int reads = 0;
    SLFileRecord *unread = record(@"/disk/e.mp3", 7, 600, 5000, 20);
    SLFileRecord *small = record(@"/disk/f.mp3", 7, 601, 12, 20);
    SLFileRecord *found = SLMatchMovedFile(wanted, @[small, unread], ^(SLFileRecord *c) {
      reads++;
      tagged(c, 200000, @"A", @"X", @"Y");
    });
    PASS(found == unread && reads == 1, "only files of the right size have their tags read");
  END_SET("same size, duration and tags")

  START_SET("where to look")
    NSSet *there = [NSSet setWithObjects: @"/home/u/Music", @"/home/u", @"/home", nil];
    NSArray *folders = SLFoldersToSearchForMissingFile(@"/home/u/Music/Band/Album/a.mp3",
      ^BOOL(NSString *f) { return [there containsObject: f]; });
    PASS([folders isEqual: (@[@"/home/u/Music", @"/home/u"])],
         "the nearest folder still there and the one above it");
    folders = SLFoldersToSearchForMissingFile(@"/gone/a.mp3", ^BOOL(NSString *f) { return NO; });
    PASS([folders count] == 0, "not the whole disk when nothing of the old place is left");
  END_SET("where to look")

  START_SET("a real folder")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = tempDir(@"scan");
    [fm removeItemAtPath: root error: NULL];
    NSString *old = [root stringByAppendingPathComponent: @"Band/Album/01 Song.mp3"];
    touch(old, @"pretend audio");
    touch([root stringByAppendingPathComponent: @"Band/Other/02 Other.mp3"], @"other audio!");
    touch([root stringByAppendingPathComponent: @".hidden/03 Hidden.mp3"], @"hidden");
    NSString *known = [root stringByAppendingPathComponent: @"Band/Other/04 Known.mp3"];
    touch(known, @"known");
    SLFileRecord *before = [SLFileRecord recordOfFileAtPath: old];
    PASS(before != nil && before.inode != 0 && before.size == 13, "a file's identity is read");
    PASS([SLFileRecord recordOfFileAtPath: [root stringByAppendingPathComponent: @"Band"]] == nil,
         "a folder is not a song's file");

    SLTrack *t = [[SLTrack new] autorelease];
    [t setPath: old];
    t.name = @"Song";
    t.totalTime = 1000;
    PASS(SLTrackTakeFileIdentity(t, before) && t.fileInode == before.inode,
         "the song takes its file's identity");
    PASS(!SLTrackTakeFileIdentity(t, before), "taking the same again is no change");

    NSString *moved = [root stringByAppendingPathComponent: @"Band/Renamed/01 Song.mp3"];
    [fm createDirectoryAtPath: [moved stringByDeletingLastPathComponent]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm moveItemAtPath: old toPath: moved error: NULL];
    [fm removeItemAtPath: [old stringByDeletingLastPathComponent] error: NULL];

    NSArray *folders = SLFoldersToSearchForMissingFile(old, ^BOOL(NSString *f) {
      return [fm fileExistsAtPath: f];
    });
    PASS([[folders objectAtIndex: 0] isEqual: [root stringByAppendingPathComponent: @"Band"]],
         "the search starts in the folder the album folder was in");
    NSArray *files = SLScanFolders(folders, [NSSet setWithObject: known], 1000, 8);
    NSArray *paths = [files valueForKey: @"path"];
    PASS([paths containsObject: moved], "the scan finds the moved file");
    PASS(![paths containsObject: known], "but not the library's own files");
    PASS([[paths componentsJoinedByString: @" "] rangeOfString: @"Hidden"].location == NSNotFound,
         "nor hidden ones");
    SLFileRecord *found = SLMatchMovedFile([SLFileRecord recordOfTrack: t], files, nil);
    PASS([found.path isEqual: moved], "and it is matched to the song by its inode");
    PASS([SLScanFolders(@[root], nil, 2, 8) count] <= 2, "the scan stops at its limit");
    [fm removeItemAtPath: root error: NULL];
  END_SET("a real folder")

  [arp release];
  return 0;
}
