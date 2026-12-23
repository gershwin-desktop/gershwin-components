/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PlayerResumeStore.m - what Player remembers per item (an audiobook, an
 * episode, any media with a stable key): the position, the rewind on
 * resume after a long pause, the speed and the bookmarks, and that all of
 * it survives being written out and read back.  Headless; writes only
 * below a fresh temporary directory. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../PlayerResumeStore.m"

static NSString *scratchDirectory(void)
{
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"player-resume-store-%d", (int)getpid()]];
  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  return dir;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = scratchDirectory();
  NSString *path = [dir stringByAppendingPathComponent: @"Nested/Playback Memory.plist"];

  START_SET("Rewind rule")
    PASS(PlayerResumeTimeAfterPause(100, 10, 5, 60) == 100,
         "a short pause resumes exactly where it stopped");
    PASS(PlayerResumeTimeAfterPause(100, 61, 5, 60) == 95,
         "a pause longer than the threshold replays the last seconds");
    PASS(PlayerResumeTimeAfterPause(3, 600, 5, 60) == 0,
         "the rewind never goes before the start");
    PASS(PlayerResumeTimeAfterPause(100, 600, 0, 60) == 100,
         "no rewind when it is set to zero");
    PASS(PlayerResumeTimeAfterPause(-4, 600, 5, 60) == 0,
         "a negative position counts as the start");
  END_SET("Rewind rule")

  START_SET("Speed")
    PASS([PlayerResumeStore clampedSpeed: 0.1f] == PlayerResumeMinimumSpeed,
         "speeds below the minimum are raised to it");
    PASS([PlayerResumeStore clampedSpeed: 9.0f] == PlayerResumeMaximumSpeed,
         "speeds above the maximum are lowered to it");
    PASS([PlayerResumeStore clampedSpeed: 1.25f] == 1.25f, "speeds in range are kept");
    PASS([PlayerResumeStore clampedSpeed: NAN] == 1.0f, "a speed that is no number is normal");
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    PASS([store speedForKey: @"unknown-item"] == 1.0f, "an unknown item plays at normal speed");
    [store setSpeed: 1.5f forKey: @"book-a"];
    PASS([store speedForKey: @"book-a"] == 1.5f, "the speed is kept per item");
    PASS([store speedForKey: @"book-b"] == 1.0f, "another item keeps its own speed");
    [store setSpeed: 7.0f forKey: @"book-a"];
    PASS([store speedForKey: @"book-a"] == 3.0f, "a stored speed is clamped");
  END_SET("Speed")

  START_SET("Positions")
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    PASS(![store hasPositionForKey: @"book-a"] && [store positionForKey: @"book-a"] == 0,
         "an unknown item starts at the beginning");
    NSDate *then = [NSDate dateWithTimeIntervalSinceReferenceDate: 1000];
    [store setPosition: 125.5 forKey: @"book-a" atDate: then];
    PASS([store hasPositionForKey: @"book-a"] && [store positionForKey: @"book-a"] == 125.5,
         "the position is kept per item");
    PASS([[store dateOfPositionForKey: @"book-a"] isEqual: then], "with the time it was kept");
    PASS([store resumePositionForKey: @"book-a"
                              atDate: [then dateByAddingTimeInterval: 20]] == 125.5,
         "resuming soon after goes on where it stopped");
    PASS([store resumePositionForKey: @"book-a"
                              atDate: [then dateByAddingTimeInterval: 3600]] == 120.5,
         "resuming an hour later replays the last five seconds");
    [store setRewindSeconds: 10];
    [store setRewindAfterPause: 30];
    PASS([store resumePositionForKey: @"book-a"
                              atDate: [then dateByAddingTimeInterval: 31]] == 115.5,
         "the rewind and its threshold can be set");
    [store setPosition: -3 forKey: @"book-a"];
    PASS([store positionForKey: @"book-a"] == 0, "a negative position is kept as the start");
    [store forgetKey: @"book-a"];
    PASS(![store hasPositionForKey: @"book-a"], "a forgotten item has no position");
  END_SET("Positions")

  START_SET("Bookmarks")
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    PASS([[store bookmarksForKey: @"book-a"] count] == 0, "an item starts without bookmarks");
    PlayerBookmark *late = [store addBookmarkAtTime: 300 note: @"The storm begins" forKey: @"book-a"];
    PlayerBookmark *early = [store addBookmarkAtTime: 20 note: nil forKey: @"book-a"];
    [store addBookmarkAtTime: 50 note: @"other item" forKey: @"book-b"];
    NSArray *marks = [store bookmarksForKey: @"book-a"];
    PASS([marks count] == 2, "bookmarks are kept per item");
    PASS([[marks objectAtIndex: 0] time] == 20 && [[marks objectAtIndex: 1] time] == 300,
         "they are listed in the order of their times");
    PASS([[late note] isEqual: @"The storm begins"], "a bookmark keeps its note");
    PASS([[early note] isEqual: @""], "a bookmark without a note has an empty one");
    PASS(![[late identifier] isEqual: [early identifier]], "each bookmark has its own identifier");
    PASS([store removeBookmark: early forKey: @"book-a"], "a bookmark can be removed");
    PASS([[store bookmarksForKey: @"book-a"] count] == 1, "and is gone from the list");
    PASS(![store removeBookmark: early forKey: @"book-a"], "removing it again does nothing");
    PASS([store addBookmarkAtTime: -5 note: @"x" forKey: @"book-a"] != nil
         && [[[store bookmarksForKey: @"book-a"] objectAtIndex: 0] time] == 0,
         "a bookmark before the start is put at the start");
  END_SET("Bookmarks")

  START_SET("Persistence")
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: path] autorelease];
    PASS(![store isDirty], "a store without a file has nothing to write");
    [store setPosition: 42 forKey: @"/books/Some Book" atDate:
      [NSDate dateWithTimeIntervalSinceReferenceDate: 5000]];
    [store setSpeed: 1.75f forKey: @"/books/Some Book"];
    [store addBookmarkAtTime: 12 note: @"Chapter two starts" forKey: @"/books/Some Book"];
    PASS([store isDirty], "a change has to be written");
    PASS([store save], "the store writes its file, making the folders it needs");
    PASS(![store isDirty], "after which nothing is left to write");
    PASS([[NSFileManager defaultManager] fileExistsAtPath: path], "the file is there");

    PlayerResumeStore *again = [[[PlayerResumeStore alloc] initWithPath: path] autorelease];
    PASS([again positionForKey: @"/books/Some Book"] == 42, "the position is read back");
    PASS([[again dateOfPositionForKey: @"/books/Some Book"] timeIntervalSinceReferenceDate] == 5000,
         "with its date");
    PASS([again speedForKey: @"/books/Some Book"] == 1.75f, "the speed is read back");
    NSArray *marks = [again bookmarksForKey: @"/books/Some Book"];
    PASS([marks count] == 1 && [[[marks lastObject] note] isEqual: @"Chapter two starts"]
         && [[marks lastObject] time] == 12, "the bookmarks are read back");
    PASS([[again keys] containsObject: @"/books/Some Book"], "the keys are listed");

    [@"not a property list {{{" writeToFile: path atomically: YES
                                   encoding: NSUTF8StringEncoding error: NULL];
    PlayerResumeStore *broken = [[[PlayerResumeStore alloc] initWithPath: path] autorelease];
    PASS(broken != nil && [[broken keys] count] == 0, "a damaged file is read as empty");

    NSDictionary *odd = @{@"version": @1, @"items": @{
      @"good": @{@"position": @10, @"bookmarks": @[@"junk", @{@"time": @"x"}, @{@"time": @7}]},
      @"bad": @"junk"}};
    [odd writeToFile: path atomically: YES];
    PlayerResumeStore *mixed = [[[PlayerResumeStore alloc] initWithPath: path] autorelease];
    PASS([mixed positionForKey: @"good"] == 10, "readable entries of a file are kept");
    PASS([[mixed bookmarksForKey: @"good"] count] == 1, "unreadable bookmarks are skipped");
    PASS(![mixed hasPositionForKey: @"bad"], "unreadable entries are skipped");
  END_SET("Persistence")

  START_SET("Two programs at once")
    NSString *both = [dir stringByAppendingPathComponent: @"both.plist"];
    PlayerResumeStore *player = [[[PlayerResumeStore alloc] initWithPath: both] autorelease];
    PlayerResumeStore *library = [[[PlayerResumeStore alloc] initWithPath: both] autorelease];
    [player setPosition: 30 forKey: @"podcast:a"];
    PASS([player save], "one program keeps a place");
    [library setPosition: 60 forKey: @"podcast:b"];
    [library setSpeed: 1.5 forKey: @"podcast:a"];
    PASS([library save], "the other keeps another, not having read the first");
    PlayerResumeStore *fresh = [[[PlayerResumeStore alloc] initWithPath: both] autorelease];
    PASS([fresh positionForKey: @"podcast:a"] == 30 && [fresh positionForKey: @"podcast:b"] == 60,
         "the file keeps both places");
    PASS([fresh speedForKey: @"podcast:a"] == 1.5f, "and a speed set beside a place the other kept");
    PASS([library positionForKey: @"podcast:a"] == 30, "the saving program has the other's place too");
    PASS([player reloadIfChanged], "the first notices the change");
    PASS([player positionForKey: @"podcast:b"] == 60, "and reads it");
    PASS(![player reloadIfChanged], "once");
    [library forgetKey: @"podcast:b"];
    [library save];
    [player setPosition: 45 forKey: @"podcast:a"];
    [player save];
    fresh = [[[PlayerResumeStore alloc] initWithPath: both] autorelease];
    PASS(![fresh hasPositionForKey: @"podcast:b"] && [fresh positionForKey: @"podcast:a"] == 45,
         "a place forgotten by one stays forgotten when the other saves");
  END_SET("Two programs at once")

  {
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                              NSUserDomainMask, YES) objectAtIndex: 0];
    PASS([[PlayerResumeStore defaultPath] isEqual:
           [support stringByAppendingPathComponent: @"Player/Playback Memory.plist"]],
         "the store lives in Player's Application Support folder");
  }

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
