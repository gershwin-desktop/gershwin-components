/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastPlaybackMemory.m - what Player and SoundLibrary both keep of
 * the episode that plays: where it goes on, its place every few seconds
 * and when paused, played once heard to the end, forgotten when it
 * ended, kept at quitting. Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastPlaybackMemory.h"
#import "PlayerResumeStore.h"
#import "PodcastEpisode.h"

static PodcastEpisode *episode(NSString *guid)
{
  PodcastEpisode *e = [[[PodcastEpisode alloc] init] autorelease];
  [e setGuid: guid];
  [e setFeedURL: @"https://example.com/feed.xml"];
  [e setStreamURL: [NSString stringWithFormat: @"https://example.com/%@.mp3", guid]];
  return e;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PodcastPlaybackMemory-%d.plist", getpid()]];
  [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];
  PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: file] autorelease];
  NSDate *t0 = [NSDate dateWithTimeIntervalSince1970: 1000000];

  START_SET("an episode heard")
    PodcastPlaybackMemory *m = [[[PodcastPlaybackMemory alloc] initWithStore: store] autorelease];
    PodcastEpisode *e = episode(@"1");
    PASS([m startEpisode: e duration: 600 atDate: t0] == 0, "a new episode starts at its start");
    PASS(![m noteState: PlayerPlaybackPlaying position: 5 duration: 600 atDate: t0], "not played yet");
    PASS(![store hasPositionForKey: PodcastResumeKey(e)], "a few seconds in, nothing kept yet");
    [m noteState: PlayerPlaybackPlaying position: 12 duration: 600 atDate: t0];
    PASS([store positionForKey: PodcastResumeKey(e)] == 12, "every ten seconds the place is kept");
    PlayerResumeStore *other = [[[PlayerResumeStore alloc] initWithPath: file] autorelease];
    PASS([other positionForKey: PodcastResumeKey(e)] == 12, "and written for the other program at once the first time");
    [m noteState: PlayerPlaybackPaused position: 15 duration: 600 atDate: t0];
    other = [[[PlayerResumeStore alloc] initWithPath: file] autorelease];
    PASS([other positionForKey: PodcastResumeKey(e)] == 15, "a pause writes the place");
    PASS([m noteState: PlayerPlaybackPlaying position: 590 duration: 600 atDate: t0],
         "near the end it counts as played, once");
    PASS(![m noteState: PlayerPlaybackPlaying position: 595 duration: 600 atDate: t0], "not again");
    [m episodeEnded];
    PASS(![store hasPositionForKey: PodcastResumeKey(e)], "heard to its end, it starts over next time");
  END_SET("an episode heard")

  START_SET("going on where it was left")
    PodcastPlaybackMemory *m = [[[PodcastPlaybackMemory alloc] initWithStore: store] autorelease];
    PodcastEpisode *e = episode(@"2");
    [store setPosition: 200 forKey: PodcastResumeKey(e) atDate: t0];
    [store setPosition: 77 forKey: @"podcast:2" atDate: t0];
    PASS([m startEpisode: e duration: 600 atDate: t0] == 200, "where it was left");
    PodcastEpisode *legacy = episode(@"3");
    [store setPosition: 50 forKey: @"podcast:3" atDate: t0];
    PASS([m startEpisode: legacy duration: 600 atDate: t0] == 50, "kept under its key of before, too");
    [m noteState: PlayerPlaybackPlaying position: 70 duration: 600 atDate: t0];
    [m noteBeforeQuittingState: PlayerPlaybackPlaying position: 73];

    PlayerResumeStore *after = [[[PlayerResumeStore alloc] initWithPath: file] autorelease];
    PASS([after positionForKey: PodcastResumeKey(legacy)] == 73, "the place at quitting is kept");
    PASS(![m noteState: PlayerPlaybackStopped position: 0 duration: 600 atDate: t0], "stopped, nothing to note");
  END_SET("going on where it was left")

  [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];
  [arp release];
  return 0;
}
