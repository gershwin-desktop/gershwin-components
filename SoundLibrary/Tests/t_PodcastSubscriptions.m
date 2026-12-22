/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastSubscriptions.m - the subscriptions and played marks Player
 * and SoundLibrary share: one file each in the podcast folder, taken
 * over from either program's defaults, and kept whole when both change
 * them at once. Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastManager.h"
#import "Podcast.h"
#import "PodcastEpisode.h"
#import "PodcastSharedFile.h"

static Podcast *show(NSString *feed, NSString *name)
{
  return [Podcast podcastWithPropertyList:
    [NSDictionary dictionaryWithObjectsAndKeys: feed, @"feedURL", name, @"name", nil]];
}

static NSArray *feeds(PodcastManager *m)
{
  return [[m subscriptions] valueForKey: @"feedURL"];
}

static PodcastEpisode *episode(NSString *feed, NSString *guid)
{
  PodcastEpisode *e = [[[PodcastEpisode alloc] init] autorelease];
  [e setGuid: guid];
  [e setFeedURL: feed];
  return e;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PodcastSubscriptions-%d", getpid()]];
  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *a = @"https://example.com/a.xml";
  NSString *b = @"https://example.com/b.xml";
  NSString *c = @"https://example.com/c.xml";

  START_SET("taken over from the defaults")
    [defaults setObject: [NSArray arrayWithObject: [show(a, @"A") propertyList]] forKey: @"PlayerPodcastSubscriptions"];
    [defaults setObject: [NSArray arrayWithObject: [episode(a, @"1") identifier]] forKey: @"PlayerPodcastPlayedEpisodes"];
    PodcastManager *player = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    PASS_EQUAL(feeds(player), [NSArray arrayWithObject: a], "the first program's subscriptions");
    PASS([player isEpisodePlayed: episode(a, @"1")], "and its played marks");
    PASS([[NSFileManager defaultManager] fileExistsAtPath: [dir stringByAppendingPathComponent: @"Subscriptions.plist"]],
         "kept in the podcast folder");
    PASS([defaults objectForKey: @"PlayerPodcastSubscriptions"] == nil
         && [defaults objectForKey: @"PlayerPodcastPlayedEpisodes"] == nil, "and no longer in the defaults");
    // The other program, with defaults of its own
    [defaults setObject: [NSArray arrayWithObject: [show(b, @"B") propertyList]] forKey: @"PlayerPodcastSubscriptions"];
    PodcastManager *library = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    PASS_EQUAL(feeds(library), ([NSArray arrayWithObjects: a, b, nil]), "the other program adds its own");
    PASS([library isEpisodePlayed: episode(a, @"1")], "and knows what the first played");
    PASS([player reloadIfChanged], "the first program notices");
    PASS_EQUAL(feeds(player), ([NSArray arrayWithObjects: a, b, nil]), "and has both");
  END_SET("taken over from the defaults")

  START_SET("both at once")
    PodcastManager *player = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    PodcastManager *library = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    [player subscribeToPodcast: show(c, @"C")];
    [library unsubscribeFromPodcast: show(a, @"A")];
    PodcastManager *fresh = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    PASS_EQUAL(feeds(fresh), ([NSArray arrayWithObjects: b, c, nil]), "a subscription and an unsubscription at once");
    PASS_EQUAL(feeds(library), ([NSArray arrayWithObjects: b, c, nil]), "the saving program has both");
    [player markEpisodes: [NSArray arrayWithObject: episode(b, @"2")] played: YES];
    [library markEpisodes: [NSArray arrayWithObject: episode(c, @"3")] played: YES];
    fresh = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    PASS([fresh isEpisodePlayed: episode(b, @"2")] && [fresh isEpisodePlayed: episode(c, @"3")],
         "episodes played in both programs are played");
    PASS([player reloadIfChanged] && [player isEpisodePlayed: episode(c, @"3")], "and known to each");
    [library markEpisodes: [NSArray arrayWithObject: episode(b, @"2")] played: NO];
    PASS([player reloadIfChanged] && ![player isEpisodePlayed: episode(b, @"2")], "marked unplayed again in the other");
  END_SET("both at once")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
