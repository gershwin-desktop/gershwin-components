/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastSharedFile.m - the podcast files Player and SoundLibrary
 * share while both run: a change written by one is noticed by the
 * other, and a save keeps what the other wrote meanwhile (changes are
 * merged key by key, the saving program's own winning). Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastSharedFile.h"
#import "PlayerResumeStore.h"

static NSString *scratch(void)
{
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PodcastSharedFile-%d", getpid()]];
  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  return dir;
}

static NSDictionary *d(id k1, id v1, id k2, id v2)
{
  NSMutableDictionary *m = [NSMutableDictionary dictionary];
  if (k1) {
    [m setObject: v1 forKey: k1];
  }
  if (k2) {
    [m setObject: v2 forKey: k2];
  }
  return m;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = scratch();

  START_SET("merging changes")
    NSDictionary *base = d(@"a", @"1", @"b", @"2");
    NSDictionary *mine = d(@"a", @"1", @"b", @"mine");
    NSDictionary *theirs = d(@"a", @"theirs", @"b", @"2");
    PASS_EQUAL(PodcastMergeChanges(base, mine, theirs), d(@"a", @"theirs", @"b", @"mine"),
               "each side's changes are kept");
    PASS_EQUAL(PodcastMergeChanges(base, d(@"a", @"1", nil, nil), theirs), d(@"a", @"theirs", nil, nil),
               "a key removed here goes");
    PASS_EQUAL(PodcastMergeChanges(base, d(@"a", @"x", @"b", @"2"), theirs), d(@"a", @"x", @"b", @"2"),
               "where both changed a key, the saving program's wins");
    PASS_EQUAL(PodcastMergeChanges(base, d(@"a", @"1", @"b", @"2"), d(@"a", @"1", @"b", @"2")),
               d(@"a", @"1", @"b", @"2"), "nothing changed, nothing lost");
    NSDictionary *nestedBase = d(@"Played", d(@"e1", @"x", nil, nil), nil, nil);
    NSDictionary *nestedMine = d(@"Played", d(@"e1", @"x", @"e2", @"y"), nil, nil);
    NSDictionary *nestedTheirs = d(@"Played", d(@"e1", @"x", @"e3", @"z"), nil, nil);
    NSDictionary *merged = PodcastMergeChanges(nestedBase, nestedMine, nestedTheirs);
    PASS([[[merged objectForKey: @"Played"] allKeys] count] == 3, "lists of lists are merged inside");
    PASS_EQUAL(PodcastMergeChanges(nil, d(@"a", @"1", nil, nil), d(@"b", @"2", nil, nil)),
               d(@"a", @"1", @"b", @"2"), "two programs writing a new file");
  END_SET("merging changes")

  START_SET("two programs on one file")
    NSString *path = [dir stringByAppendingPathComponent: @"Shared/Library.plist"];
    PodcastSharedFile *one = [[[PodcastSharedFile alloc] initWithPath: path] autorelease];
    PodcastSharedFile *two = [[[PodcastSharedFile alloc] initWithPath: path] autorelease];
    PASS([one read] == nil && [two read] == nil, "nothing written yet");
    PASS([[one save: d(@"a", @"1", nil, nil)] isEqual: d(@"a", @"1", nil, nil)], "the first writes");
    PASS([[NSFileManager defaultManager] fileExistsAtPath: path], "its folder is made");
    PASS([two changedOnDisk], "the other notices");
    PASS(![one changedOnDisk], "the writer does not");
    PASS_EQUAL([two save: d(@"b", @"2", nil, nil)], d(@"a", @"1", @"b", @"2"),
               "a save keeps what the other wrote meanwhile");
    PASS_EQUAL([NSDictionary dictionaryWithContentsOfFile: path], d(@"a", @"1", @"b", @"2"), "on disk");
    PASS_EQUAL([one read], d(@"a", @"1", @"b", @"2"), "read again, both");
    PASS(![one changedOnDisk], "and then up to date");
    [@"not a list" writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    PASS([one read] == nil, "a damaged file reads as nothing");
  END_SET("two programs on one file")

  START_SET("the folder both use")
    PodcastSetStorageDirectory(dir);
    PASS_EQUAL(PodcastStorageFile(@"Subscriptions.plist"), [dir stringByAppendingPathComponent: @"Subscriptions.plist"],
               "files are kept in one folder");
    NSString *old = [dir stringByAppendingPathComponent: @"Old Up Next.plist"];
    [@"old" writeToFile: old atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    NSString *adopted = PodcastStorageFileAdopting(@"Up Next.plist", old);
    PASS_EQUAL([NSString stringWithContentsOfFile: adopted encoding: NSUTF8StringEncoding error: NULL], @"old",
               "a program's own file from before is taken over once");
    [@"older" writeToFile: old atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    adopted = PodcastStorageFileAdopting(@"Up Next.plist", old);
    PASS_EQUAL([NSString stringWithContentsOfFile: adopted encoding: NSUTF8StringEncoding error: NULL], @"old",
               "and never over the shared one");
    PodcastSetStorageDirectory(nil);
    NSString *support = [[[PlayerResumeStore defaultPath] stringByDeletingLastPathComponent]
                          stringByDeletingLastPathComponent];
    PASS_EQUAL([PodcastStorageFile(@"x") stringByDeletingLastPathComponent],
               [support stringByAppendingPathComponent: @"Podcasts"],
               "Application Support/Podcasts, beside Player's own, unless a test says otherwise");
  END_SET("the folder both use")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
