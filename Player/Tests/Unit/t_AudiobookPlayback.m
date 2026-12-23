/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_AudiobookPlayback.m - where a playing book is and what is kept of it:
 * switching books, skips across its files while one opens, playing to the
 * end.  A fake media player, so it is fast and headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "FakeMedia.h"
#import "Audiobook.h"
#import "AudiobookLibrary.h"
#import "AudiobookPlayback.h"
#import "PlayerResumeStore.h"
#import "PlayerSession.h"

/* Passes the session's changes on, as the controller does */
@interface Forwarder : NSObject <PlayerSessionDelegate>
{
@public
  AudiobookPlayback *playback;
  NSString *bookAtLastChange;   /* the title, or "none" */
}
@end

@implementation Forwarder
- (void)playerSessionDidChangeState:(PlayerSession *)s
{
  bookAtLastChange = [[playback book] title] ?: @"none";
  [playback sessionDidChangeState];
}
- (void)playerSessionDidChangeTrack:(PlayerSession *)s { [playback sessionDidChangeTrack]; }
@end

static BOOL near(NSTimeInterval a, NSTimeInterval b)
{
  return fabs(a - b) < 0.01;
}

/* Twelve files of a minute each */
static Audiobook *twelveFiles(void)
{
  NSMutableArray *chapters = [NSMutableArray array];
  int i;
  for (i = 1; i <= 12; i++)
    {
      [chapters addObject: @{@"path": [NSString stringWithFormat: @"/books/Twelve/%02d.mp3", i],
                             @"start": @0, @"duration": @60}];
    }
  return [Audiobook audiobookWithPropertyList: @{@"identifier": @"/books/Twelve",
                                                 @"title": @"Twelve Files",
                                                 @"chapters": chapters}];
}

/* One file of five chapters of a minute each */
static Audiobook *fiveChapters(void)
{
  NSMutableArray *chapters = [NSMutableArray array];
  int i;
  for (i = 0; i < 5; i++)
    {
      [chapters addObject: @{@"path": @"/books/five.m4b", @"start": @(i * 60), @"duration": @60}];
    }
  return [Audiobook audiobookWithPropertyList: @{@"identifier": @"/books/five.m4b",
                                                 @"title": @"Five Chapter Book",
                                                 @"chapters": chapters}];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Audiobook *twelve = twelveFiles();
  Audiobook *five = fiveChapters();
  PASS(twelve != nil && five != nil && near([five duration], 300), "the test books are made");

  START_SET("switching books keeps the place of both")
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    AudiobookLibrary *library = [[[AudiobookLibrary alloc] initWithPath: nil store: store] autorelease];
    FakeMedia *m = [[FakeMedia new] autorelease];
    m->length = 60;
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    AudiobookPlayback *p = [[[AudiobookPlayback alloc] initWithSession: s library: library] autorelease];
    Forwarder *f = [[Forwarder new] autorelease];
    f->playback = p;
    [s setDelegate: f];
    [library addBook: twelve];
    [library addBook: five];
    [library setPosition: 250 ofBook: five];

    [p playBook: twelve atTime: 4 * 60 + 10];
    PASS([s state] == PlayerPlaybackPlaying && [[s playlist] currentIndex] == 4
         && near(m->position, 10), "a book plays from the file and time of its place");
    m->position = 30;
    PASS(near([p currentTime], 270), "its place is its file's start and the time in it");
    [p playBook: five atTime: [library resumePositionOfBook: five]];
    PASS(near([library positionOfBook: twelve], 270), "switching keeps the place of the book left");
    PASS(near([library positionOfBook: five], 250),
         "and the other book is not taken as finished by the file the first was in");
    PASS([p isCurrentBook: five] && near([p currentTime], 250) && near(m->position, 250),
         "it plays where it was left");
    [p playBook: twelve atTime: [library resumePositionOfBook: twelve]];
    PASS(near([library positionOfBook: five], 250) && near([p currentTime], 270),
         "and back again");
  END_SET("switching books keeps the place of both")

  START_SET("skips across files while one opens")
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    AudiobookLibrary *library = [[[AudiobookLibrary alloc] initWithPath: nil store: store] autorelease];
    FakeMedia *m = [[FakeMedia new] autorelease];
    m->length = 60;
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    AudiobookPlayback *p = [[[AudiobookPlayback alloc] initWithSession: s library: library] autorelease];
    Forwarder *f = [[Forwarder new] autorelease];
    f->playback = p;
    [s setDelegate: f];
    [library addBook: twelve];
    m->slow = YES;
    [p playBook: twelve atTime: 43];
    PASS([s state] == PlayerPlaybackOpening && near([p currentTime], 43),
         "a book opening is where it will start");
    [m finishConnecting];
    int i;
    for (i = 0; i < 6; i++)
      {
        [p skipBy: 5];
      }
    PASS([s state] == PlayerPlaybackOpening && [[s playlist] currentIndex] == 1,
         "skipping past the end of a file opens the next one");
    PASS(near([p currentTime], 73), "six skips of 5 s from 0:43 are at 1:13 while it opens");
    [m finishConnecting];
    PASS([s state] == PlayerPlaybackPlaying && near(m->position, 13) && near([p currentTime], 73),
         "and it plays there");
    [p skipBy: -20];
    PASS([[s playlist] currentIndex] == 0 && near([p currentTime], 53),
         "skipping back opens the file before");
  END_SET("skips across files while one opens")

  START_SET("a book that plays to its end is finished")
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    AudiobookLibrary *library = [[[AudiobookLibrary alloc] initWithPath: nil store: store] autorelease];
    FakeMedia *m = [[FakeMedia new] autorelease];
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    AudiobookPlayback *p = [[[AudiobookPlayback alloc] initWithSession: s library: library] autorelease];
    Forwarder *f = [[Forwarder new] autorelease];
    f->playback = p;
    [s setDelegate: f];
    [library addBook: twelve];
    [library addBook: five];

    m->length = 300;
    [p playBook: five atTime: 100];
    [p seekToTime: 290];
    [m finishTrack];
    PASS([s state] == PlayerPlaybackStopped && near([library positionOfBook: five], 300),
         "a book of one file played to its end is at its end");
    PASS([[library progressTextOfBook: five] isEqual: @"Finished"], "and shown as finished");
    PASS(near([p currentTime], 300), "a stopped book is where it was left");

    m->length = 60;
    [p playBook: twelve atTime: 11 * 60 + 50];
    [m finishTrack];
    PASS([s state] == PlayerPlaybackStopped && near([library positionOfBook: twelve], 720),
         "a book of files played to the end of the last is at its end");

    [library setPosition: 0 ofBook: twelve];
    [p playBook: twelve atTime: 11 * 60 + 50];
    m->position = 55;
    [p stop];
    PASS(near([library positionOfBook: twelve], 715), "a book stopped near its end is not finished");
    [p seekToTime: 30];
    PASS(near([library positionOfBook: twelve], 30) && near([p currentTime], 30),
         "seeking a stopped book moves where it goes on");
    [p playBook: twelve atTime: 30];
    [p forgetBook];
    PASS([p book] == nil && near([p currentTime], 0), "a removed book is forgotten");
    PASS([s state] == PlayerPlaybackStopped && [f->bookAtLastChange isEqual: @"none"],
         "already when its playing stops, so nothing is said about it any more");
  END_SET("a book that plays to its end is finished")

  [arp release];
  return 0;
}
