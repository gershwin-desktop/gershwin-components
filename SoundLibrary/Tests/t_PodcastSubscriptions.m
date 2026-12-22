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

  START_SET("subscribing as both programs do")
    PodcastManager *m = [[[PodcastManager alloc] initWithDirectory: dir] autorelease];
    NSString *feedFile = [dir stringByAppendingPathComponent: @"river.xml"];
    [@"<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>River Talk</title>"
     @"<item><guid>r1</guid><title>Flood</title><enclosure url=\"https://example.com/r1.mp3\" type=\"audio/mpeg\"/></item>"
     @"</channel></rss>" writeToFile: feedFile atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    __block Podcast *subscribed = nil;
    __block NSString *failure = @"not yet";
    __block NSArray *read = nil;
    [m subscribeToFeedAddress: [[NSURL fileURLWithPath: feedFile] absoluteString]
                   completion: ^(Podcast *show, NSArray *episodes, NSString *error) {
      subscribed = [show retain];
      read = [episodes retain];
      failure = [error copy];
    }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
    while ([failure isEqual: @"not yet"] && [limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
    PASS(failure == nil && [[subscribed name] isEqual: @"River Talk"], "a feed is read and subscribed to by its own name");
    PASS([read count] == 1, "its episodes come along");
    PASS([m isSubscribed: subscribed], "and it is subscribed to");
    failure = @"not yet";
    [m subscribeToFeedAddress: @"not an address" completion: ^(Podcast *show, NSArray *episodes, NSString *error) {
      failure = [error copy];
    }];
    PASS([failure length] > 0 && ![failure isEqual: @"not yet"], "a mistyped address is said at once");

    NSString *opml = @"<?xml version=\"1.0\"?><opml version=\"2.0\"><body>"
      @"<outline type=\"rss\" text=\"Sea\" xmlUrl=\"https://example.com/sea.xml\"/>"
      @"<outline type=\"rss\" text=\"B\" xmlUrl=\"https://example.com/b.xml\"/></body></opml>";
    NSArray *added = nil;
    NSString *said = [m importPodcastsFromData: [opml dataUsingEncoding: NSUTF8StringEncoding] added: &added];
    PASS([added count] == 1 && [[[added objectAtIndex: 0] feedURL] isEqual: @"https://example.com/sea.xml"],
         "importing subscribes to the shows not subscribed to yet");
    PASS_EQUAL(said, @"Subscribed to 1 podcast.", "and says how many");
    said = [m importPodcastsFromData: [opml dataUsingEncoding: NSUTF8StringEncoding] added: &added];
    PASS_EQUAL(said, @"You are subscribed to all of these podcasts already.", "a second time, none");
    PASS([m importPodcastsFromData: [@"<html>no</html>" dataUsingEncoding: NSUTF8StringEncoding] added: &added] == nil,
         "a file that is no OPML says nothing; the caller says it cannot be read");
  END_SET("subscribing as both programs do")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
