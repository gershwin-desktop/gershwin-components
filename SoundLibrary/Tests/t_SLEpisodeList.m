/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLEpisodeList.m - what the episode list says while a show's feed is
 * read: the episodes kept from before at once, "Loading" only while
 * nothing is known, and a failed reading said only when there is
 * nothing to show instead. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLEpisodeList.h"
#import "PodcastEpisode.h"
#import "Podcast.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  PodcastEpisode *e = [[[PodcastEpisode alloc] init] autorelease];
  [e setStreamURL: @"https://example.com/1.mp3"];
  NSArray *kept = [NSArray arrayWithObject: e];

  START_SET("a show chosen")
    PASS_EQUAL(SLEpisodesShown(kept, nil), kept, "the episodes kept from before show at once");
    PASS_EQUAL(SLEpisodesShown(nil, kept), kept, "else those the feed just gave");
    PASS_EQUAL(SLEpisodesShown(nil, nil), [NSArray array], "else none");
    PASS_EQUAL(SLEpisodesEmptyMessage(nil, YES, nil, PodcastEpisodesAll), @"Loading Episodes...",
               "while the feed is read and nothing is known, it says so");
    PASS_EQUAL(SLEpisodesEmptyMessage([NSArray array], NO, nil, PodcastEpisodesAll), @"This podcast has no episodes.",
               "a show read and empty");
    PASS_EQUAL(SLEpisodesEmptyMessage(nil, NO, @"The server did not answer.", PodcastEpisodesAll),
               @"The episodes could not be loaded: The server did not answer.", "a reading that failed");
    PASS_EQUAL(SLEpisodesEmptyMessage(kept, NO, @"The server did not answer.", PodcastEpisodesUnplayed),
               @"Every episode of this podcast was played.",
               "with episodes kept, a failed reading does not stand in for them");
    PASS_EQUAL(SLEpisodesEmptyMessage(kept, YES, nil, PodcastEpisodesDownloaded),
               @"No episode of this podcast is downloaded.", "the filter's message while reading");
  END_SET("a show chosen")

  START_SET("the picture beside the sources")
    Podcast *chosen = [Podcast podcastWithPropertyList:
      [NSDictionary dictionaryWithObject: @"https://example.com/a" forKey: @"feedURL"]];
    Podcast *heard = [Podcast podcastWithPropertyList:
      [NSDictionary dictionaryWithObject: @"https://example.com/b" forKey: @"feedURL"]];
    NSString *song = @"a song chosen";
    NSString *playing = @"the song that plays";
    PASS(SLArtworkSubject(YES, chosen, nil, playing, heard) == chosen, "among podcasts, the show chosen");
    PASS(SLArtworkSubject(YES, nil, nil, nil, heard) == heard, "else the show heard");
    PASS(SLArtworkSubject(NO, chosen, song, playing, heard) == song, "among songs, the song chosen");
    PASS(SLArtworkSubject(NO, nil, nil, playing, heard) == playing, "else the song that plays");
    PASS(SLArtworkSubject(NO, nil, nil, nil, heard) == heard, "else the show of the episode heard");
    PASS(SLArtworkSubject(NO, nil, nil, nil, nil) == nil, "else nothing");
  END_SET("the picture beside the sources")

  [arp release];
  return 0;
}
