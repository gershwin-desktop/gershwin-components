/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastLibrary.m - what Player's shared podcast library keeps of the
 * subscribed shows: episodes merged over readings and kept between
 * launches, which are New, checks and their errors, the validators of
 * conditional requests, per-show settings and the rules they make for
 * downloads, when shows are due to be checked, and the episode filters.
 * Works in a scratch folder. */

#import <Foundation/Foundation.h>
#include <unistd.h>
#import "Testing.h"
#import "PodcastLibrary.h"
#import "PodcastShowSettings.h"
#import "PodcastFeedParser.h"
#import "PodcastEpisode.h"
#import "PodcastListening.h"
#import "PlayerResumeStore.h"

static PodcastEpisode *episode(NSString *guid, NSTimeInterval date)
{
  PodcastEpisode *e = [[[PodcastEpisode alloc] init] autorelease];
  [e setGuid: guid];
  [e setTitle: [@"Episode " stringByAppendingString: guid]];
  [e setStreamURL: [NSString stringWithFormat: @"https://example.com/%@.mp3", guid]];
  if (date > 0) {
    [e setPubDate: [NSDate dateWithTimeIntervalSince1970: date]];
  }
  return e;
}

static NSArray *guids(NSArray *episodes)
{
  return [episodes valueForKey: @"guid"];
}

static NSArray *list(NSString *first, ...)
{
  NSMutableArray *a = [NSMutableArray array];
  va_list ap;
  va_start(ap, first);
  for (NSString *s = first; s != nil; s = va_arg(ap, NSString *)) {
    [a addObject: s];
  }
  va_end(ap);
  return a;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PodcastLibrary-%d", (int)getpid()]];
  NSString *file = [dir stringByAppendingPathComponent: @"Podcast Library.plist"];
  NSString *feed = @"https://example.com/feed.xml";
  NSDate *monday = [NSDate dateWithTimeIntervalSince1970: 1800000000];
  NSDate *tuesday = [monday dateByAddingTimeInterval: 86400];
  NSDate *nextWeek = [monday dateByAddingTimeInterval: 8 * 86400];

  START_SET("readings of a feed")
    PodcastLibrary *lib = [[[PodcastLibrary alloc] initWithFile: file] autorelease];
    PASS([lib episodesOfFeed: feed] == nil, "nothing before the first reading");
    NSArray *first = [NSArray arrayWithObjects: episode(@"e1", 1000), episode(@"e3", 3000),
                                                episode(@"e2", 2000), nil];
    NSArray *fresh = [lib noteEpisodes: first ofFeed: feed atDate: monday];
    PASS_EQUAL(guids(fresh), list(@"e3", nil), "subscribing: only the newest episode is new");
    PASS_EQUAL(guids([lib episodesOfFeed: feed]), list(@"e3", @"e2", @"e1", nil), "kept newest first");
    PASS([lib isEpisodeNew: episode(@"e3", 0) ofFeed: feed atDate: monday], "the newest is marked New");
    PASS(![lib isEpisodeNew: episode(@"e2", 0) ofFeed: feed atDate: monday], "the archive is not");

    // The feed drops e1 and gains e4 and e5; e2 got a new title
    PodcastEpisode *renamed = episode(@"e2", 2000);
    [renamed setTitle: @"Corrected"];
    NSArray *second = [NSArray arrayWithObjects: episode(@"e5", 5000), episode(@"e4", 4000),
                                                 episode(@"e3", 3000), renamed, nil];
    fresh = [lib noteEpisodes: second ofFeed: feed atDate: tuesday];
    PASS_EQUAL(guids(fresh), list(@"e5", @"e4", nil), "what came out since, newest first");
    PASS_EQUAL(guids([lib episodesOfFeed: feed]), list(@"e5", @"e4", @"e3", @"e2", @"e1", nil),
               "an episode the feed dropped stays");
    PASS_EQUAL([[[lib episodesOfFeed: feed] objectAtIndex: 3] title], @"Corrected",
               "the latest reading's copy wins");
    PASS([[lib noteEpisodes: second ofFeed: feed atDate: tuesday] count] == 0, "the same reading, nothing new");
    PASS([lib isEpisodeNew: episode(@"e5", 0) ofFeed: feed atDate: tuesday], "new on the day it came");
    PASS(![lib isEpisodeNew: episode(@"e5", 0) ofFeed: feed atDate: nextWeek], "no longer a week on");
    PASS_EQUAL([lib firstSeenDateOfEpisode: episode(@"e4", 0) ofFeed: feed], tuesday, "when it was first seen");

    NSArray *undated = [NSArray arrayWithObjects: episode(@"u1", 0), episode(@"e6", 6000), nil];
    [lib noteEpisodes: undated ofFeed: feed atDate: tuesday];
    PASS_EQUAL([guids([lib episodesOfFeed: feed]) lastObject], @"u1", "an episode without a date goes last");
    PASS([lib isDirty], "changes wait to be saved");
    PASS([lib save] && ![lib isDirty], "saved");
  END_SET("readings of a feed")

  START_SET("checks")
    PodcastLibrary *lib = [[[PodcastLibrary alloc] initWithFile: file] autorelease];
    PASS([[lib episodesOfFeed: feed] count] == 7, "the episodes are read back");
    PASS([lib isEpisodeNew: episode(@"e5", 0) ofFeed: feed atDate: tuesday], "and what is new");

    PodcastFeedFetch *failed = [[[PodcastFeedFetch alloc] init] autorelease];
    [failed setOutcome: PodcastFetchFailed];
    [failed setErrorText: @"No connection to the server"];
    PASS([[lib noteFetch: failed ofFeed: feed atDate: tuesday] count] == 0, "a failed check brings nothing");
    PASS_EQUAL([lib errorOfFeed: feed], @"No connection to the server", "and is kept with the show");
    PASS_EQUAL([lib lastCheckOfFeed: feed], tuesday, "it was a check all the same");
    PASS([[lib episodesOfFeed: feed] count] == 7, "the episodes stay");

    PodcastFeedFetch *read = [[[PodcastFeedFetch alloc] init] autorelease];
    PodcastFeed *f = [[[PodcastFeed alloc] init] autorelease];
    [f setEpisodes: [NSArray arrayWithObject: episode(@"e7", 7000)]];
    [read setOutcome: PodcastFetchRead];
    [read setFeed: f];
    [read setEtag: @"\"abc\""];
    [read setLastModified: @"Thu, 01 Jan 2026 00:00:00 GMT"];
    PASS_EQUAL(guids([lib noteFetch: read ofFeed: feed atDate: nextWeek]), list(@"e7", nil), "a reading's new episode");
    PASS([lib errorOfFeed: feed] == nil, "the error is gone");
    PASS_EQUAL([lib etagOfFeed: feed], @"\"abc\"", "the ETag for the next check");
    PASS_EQUAL([lib lastModifiedOfFeed: feed], @"Thu, 01 Jan 2026 00:00:00 GMT", "and the date");

    PodcastFeedFetch *same = [[[PodcastFeedFetch alloc] init] autorelease];
    [same setOutcome: PodcastFetchUnchanged];
    PASS([[lib noteFetch: same ofFeed: feed atDate: nextWeek] count] == 0, "unchanged: nothing new");
    PASS_EQUAL([lib etagOfFeed: feed], @"\"abc\"", "the validators stay when the answer has none");
    PASS([[lib episodesOfFeed: feed] count] == 8, "nor are episodes lost");

    PodcastEpisode *e5 = episode(@"e5", 0);
    [e5 setFeedURL: feed];
    [lib setPlayedDate: tuesday ofEpisode: e5];
    PASS_EQUAL([lib playedDateOfEpisode: e5], tuesday, "when an episode was played");
    [lib save];
    PodcastLibrary *again = [[[PodcastLibrary alloc] initWithFile: file] autorelease];
    PASS_EQUAL([again playedDateOfEpisode: e5], tuesday, "kept");
    PASS_EQUAL([again etagOfFeed: feed], @"\"abc\"", "the validators are kept");
    [again forgetFeed: feed];
    PASS([again episodesOfFeed: feed] == nil && [again playedDateOfEpisode: e5] == nil
         && [[again feeds] count] == 0, "unsubscribing forgets the show");
  END_SET("checks")

  START_SET("settings")
    PodcastLibrary *lib = [[[PodcastLibrary alloc] initWithFile: file] autorelease];
    PASS([[lib settingsOfFeed: feed] isDefault], "a show follows the preferences until set");
    PodcastShowSettings *s = [PodcastShowSettings defaultSettings];
    [s setCheck: PodcastCheckNever];
    [s setDownload: PodcastDownloadLatest];
    [s setKeep: PodcastKeepLast];
    [s setKeepCount: 2];
    [s setDeletePlayedAfterDays: 3];
    [lib setSettings: s ofFeed: feed];
    [lib save];
    PodcastShowSettings *back = [[[[PodcastLibrary alloc] initWithFile: file] autorelease] settingsOfFeed: feed];
    PASS_EQUAL(back, s, "settings are kept");
    PASS([back keepCount] == 2 && [back deletePlayedAfterDays] == 3, "all of them");
    [s setKeepCount: 0];
    PASS([s keepCount] == 1, "at least one episode is kept");
    PASS([[PodcastShowSettings settingsWithPropertyList: [NSDictionary dictionaryWithObject: @"Sometimes"
                                                                                     forKey: @"Check"]] isDefault],
         "what is not known reads as the default");
  END_SET("settings")

  START_SET("downloads the settings make")
    PodcastShowSettings *s = [PodcastShowSettings defaultSettings];
    NSArray *fresh = [NSArray arrayWithObjects: episode(@"n3", 3), episode(@"n2", 2), episode(@"n1", 1), nil];
    PASS([[s episodesToDownloadAmong: fresh fallback: PodcastDownloadNone] count] == 0,
         "the default follows the preference: none");
    PASS_EQUAL(guids([s episodesToDownloadAmong: fresh fallback: PodcastDownloadAllNew]),
               list(@"n3", @"n2", @"n1", nil), "or every new one");
    [s setDownload: PodcastDownloadLatest];
    PASS_EQUAL(guids([s episodesToDownloadAmong: fresh fallback: PodcastDownloadAllNew]), list(@"n3", nil),
               "the show's own choice wins: the latest");
    [s setDownload: PodcastDownloadNone];
    PASS([[s episodesToDownloadAmong: fresh fallback: PodcastDownloadAllNew] count] == 0, "or none");

    NSArray *all = [NSArray arrayWithObjects: episode(@"d5", 5), episode(@"d4", 4), episode(@"d3", 3),
                                              episode(@"d2", 2), episode(@"d1", 1), nil];
    NSSet *downloadedSet = [NSSet setWithObjects: @"d5", @"d4", @"d3", @"d1", nil];
    NSSet *playedSet = [NSSet setWithObjects: @"d4", @"d1", nil];
    BOOL (^downloaded)(PodcastEpisode *) = ^BOOL(PodcastEpisode *e) { return [downloadedSet containsObject: [e guid]]; };
    BOOL (^played)(PodcastEpisode *) = ^BOOL(PodcastEpisode *e) { return [playedSet containsObject: [e guid]]; };
    NSDate *(^playedDate)(PodcastEpisode *) = ^NSDate *(PodcastEpisode *e) {
      return [[e guid] isEqual: @"d4"] ? monday : nil;
    };
    PodcastShowSettings *k = [PodcastShowSettings defaultSettings];
    PASS([[k downloadsToRemoveAmong: all downloaded: downloaded played: played playedDate: playedDate
                             atDate: nextWeek] count] == 0, "everything is kept by default");
    [k setKeep: PodcastKeepLast];
    [k setKeepCount: 2];
    PASS_EQUAL(guids([k downloadsToRemoveAmong: all downloaded: downloaded played: played playedDate: playedDate
                                        atDate: nextWeek]), list(@"d3", @"d1", nil),
               "the last two: older downloads go");
    [k setKeep: PodcastKeepUnplayed];
    PASS_EQUAL(guids([k downloadsToRemoveAmong: all downloaded: downloaded played: played playedDate: playedDate
                                        atDate: nextWeek]), list(@"d4", @"d1", nil),
               "unplayed only: the played go");
    [k setKeep: PodcastKeepAll];
    [k setDeletePlayedAfterDays: 7];
    PASS_EQUAL(guids([k downloadsToRemoveAmong: all downloaded: downloaded played: played playedDate: playedDate
                                        atDate: nextWeek]), list(@"d4", nil),
               "played a week ago goes; played at a time not known stays");
    PASS([[k downloadsToRemoveAmong: all downloaded: downloaded played: played playedDate: playedDate
                             atDate: tuesday] count] == 0, "played a day ago stays");
  END_SET("downloads the settings make")

  START_SET("when shows are checked")
    PodcastShowSettings *s = [PodcastShowSettings defaultSettings];
    PASS(PodcastRefreshIsDue(PodcastRefreshDaily, s, nil, monday), "never checked: due");
    PASS(!PodcastRefreshIsDue(PodcastRefreshDaily, s, monday, [monday dateByAddingTimeInterval: 3600]),
         "daily: not an hour later");
    PASS(PodcastRefreshIsDue(PodcastRefreshDaily, s, monday, tuesday), "daily: a day later");
    PASS(PodcastRefreshIsDue(PodcastRefreshHourly, s, monday, [monday dateByAddingTimeInterval: 3590]),
         "a timer a little early still finds it due");
    PASS(!PodcastRefreshIsDue(PodcastRefreshWeekly, s, monday, tuesday), "weekly: not a day later");
    PASS(!PodcastRefreshIsDue(PodcastRefreshManually, s, nil, nextWeek), "manually: never on its own");
    [s setCheck: PodcastCheckNever];
    PASS(!PodcastRefreshIsDue(PodcastRefreshHourly, s, nil, nextWeek), "a show set to never: never");
    PASS(PodcastRefreshSeconds(PodcastRefreshWeekly) == 7 * 86400, "a week");
  END_SET("when shows are checked")

  START_SET("filters")
    NSArray *all = [NSArray arrayWithObjects: episode(@"f1", 1), episode(@"f3", 3), episode(@"f2", 2), nil];
    NSSet *playedSet = [NSSet setWithObject: @"f3"];
    BOOL (^played)(PodcastEpisode *) = ^BOOL(PodcastEpisode *e) { return [playedSet containsObject: [e guid]]; };
    BOOL (^downloaded)(PodcastEpisode *) = ^BOOL(PodcastEpisode *e) { return [[e guid] isEqual: @"f1"]; };
    PASS_EQUAL(guids(PodcastEpisodesNewestFirst(all)), list(@"f3", @"f2", @"f1", nil), "newest first");
    PASS_EQUAL(guids(PodcastFilterEpisodes(all, PodcastEpisodesAll, played, downloaded)),
               list(@"f1", @"f3", @"f2", nil), "all");
    PASS_EQUAL(guids(PodcastFilterEpisodes(all, PodcastEpisodesUnplayed, played, downloaded)),
               list(@"f1", @"f2", nil), "unplayed");
    PASS_EQUAL(guids(PodcastFilterEpisodes(all, PodcastEpisodesDownloaded, played, downloaded)),
               list(@"f1", nil), "downloaded");
    PASS(PodcastUnplayedCount(all, played) == 2, "the unplayed are counted");
  END_SET("filters")

  START_SET("episodes are known within their show")
    NSString *feedA = @"https://a.example.com/feed.xml";
    NSString *feedB = @"https://b.example.com/feed.xml";
    PodcastLibrary *shows = [[[PodcastLibrary alloc] initWithFile: nil] autorelease];
    PodcastEpisode *a1 = episode(@"1", 1800000000);
    PodcastEpisode *b1 = episode(@"1", 1800000000);
    [b1 setStreamURL: @"https://b.example.com/1.mp3"];
    [shows noteEpisodes: [NSArray arrayWithObject: a1] ofFeed: feedA atDate: monday];
    [shows noteEpisodes: [NSArray arrayWithObject: b1] ofFeed: feedB atDate: monday];
    PodcastEpisode *keptA = [[shows episodesOfFeed: feedA] firstObject];
    PodcastEpisode *keptB = [[shows episodesOfFeed: feedB] firstObject];
    PASS(![[keptA identifier] isEqual: [keptB identifier]],
         "two shows' episodes with the same guid are two episodes (%s, %s)",
         [[keptA identifier] UTF8String], [[keptB identifier] UTF8String]);
    PASS_EQUAL([keptA feedURL], feedA, "an episode knows its show");
    [shows setPlayedDate: monday ofEpisode: keptA];
    PASS([shows playedDateOfEpisode: keptB] == nil, "playing one does not mark the other");
    PASS(![PodcastResumeKey(keptA) isEqual: PodcastResumeKey(keptB)], "nor share its place");

    PodcastEpisode *again = episode(@"1", 1800000000);
    [again setTitle: @"A new title"];
    [shows noteEpisodes: [NSArray arrayWithObject: again] ofFeed: feedA atDate: nextWeek];
    PASS([[shows episodesOfFeed: feedA] count] == 1
         && [[[[shows episodesOfFeed: feedA] firstObject] title] isEqual: @"A new title"],
         "a title edited in the feed is the same episode");
    PASS(![shows isEpisodeNew: [[shows episodesOfFeed: feedA] firstObject] ofFeed: feedA atDate: nextWeek],
         "and is not New again");
  END_SET("episodes are known within their show")

  START_SET("the same guid twice in one feed")
    NSString *dupFeed = @"<rss><channel><title>Dups</title>"
      @"<item><title>A</title><guid>same</guid><enclosure url=\"https://e.com/a.mp3\"/></item>"
      @"<item><title>B</title><guid>same</guid><enclosure url=\"https://e.com/b.mp3\"/></item>"
      @"<item><title>C</title><enclosure url=\"https://e.com/c.mp3\"/></item>"
      @"<item><title>D</title><enclosure url=\"https://e.com/c.mp3\"/></item>"
      @"</channel></rss>";
    NSArray *read = [[PodcastFeedParser feedWithData: [dupFeed dataUsingEncoding: NSUTF8StringEncoding]] episodes];
    PASS([read count] == 4, "every item is read");
    PASS([[NSSet setWithArray: [read valueForKey: @"identifier"]] count] == 4, "each known apart");
    PodcastLibrary *dups = [[[PodcastLibrary alloc] initWithFile: nil] autorelease];
    [dups noteEpisodes: read ofFeed: @"https://e.com/dups.xml" atDate: monday];
    PASS([[dups episodesOfFeed: @"https://e.com/dups.xml"] count] == 4, "and all are kept");
    NSArray *reread = [[PodcastFeedParser feedWithData: [dupFeed dataUsingEncoding: NSUTF8StringEncoding]] episodes];
    [dups noteEpisodes: reread ofFeed: @"https://e.com/dups.xml" atDate: tuesday];
    PASS([[dups episodesOfFeed: @"https://e.com/dups.xml"] count] == 4, "read again, the same four");
  END_SET("the same guid twice in one feed")

  START_SET("what was kept before episodes were known within their show")
    NSString *oldFile = [dir stringByAppendingPathComponent: @"Old Library.plist"];
    NSDictionary *oldShow = [NSDictionary dictionaryWithObjectsAndKeys:
      [NSArray arrayWithObject: [episode(@"old-1", 1800000000) propertyList]], @"Episodes",
      [NSDictionary dictionaryWithObject: monday forKey: @"old-1"], @"FirstSeen", nil];
    NSDictionary *oldPlist = [NSDictionary dictionaryWithObjectsAndKeys:
      [NSDictionary dictionaryWithObject: oldShow forKey: feed], @"Shows",
      [NSDictionary dictionaryWithObject: tuesday forKey: @"old-1"], @"Played", nil];
    [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
    [oldPlist writeToFile: oldFile atomically: YES];
    PodcastLibrary *old = [[[PodcastLibrary alloc] initWithFile: oldFile] autorelease];
    PodcastEpisode *kept = [[old episodesOfFeed: feed] firstObject];
    PASS_EQUAL([old firstSeenDateOfEpisode: kept ofFeed: feed], monday, "when it was first seen is still known");
    PASS_EQUAL([old playedDateOfEpisode: kept], tuesday, "and when it was played");

    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath:
      [dir stringByAppendingPathComponent: @"Playback Memory.plist"]] autorelease];
    [store setPosition: 125 forKey: @"podcast:old-1"];
    PodcastMigrateResumeMemory(store, kept);
    PASS([store hasPositionForKey: PodcastResumeKey(kept)] && [store positionForKey: PodcastResumeKey(kept)] == 125,
         "the place it was left at moves to its new key");
    PASS(![store hasPositionForKey: @"podcast:old-1"], "and is not kept twice");
  END_SET("what was kept before episodes were known within their show")

  START_SET("Player and SoundLibrary at once")
    NSString *both = [dir stringByAppendingPathComponent: @"Both.plist"];
    NSString *feed = @"https://example.com/both.xml";
    PodcastLibrary *player = [[[PodcastLibrary alloc] initWithFile: both] autorelease];
    PodcastLibrary *library = [[[PodcastLibrary alloc] initWithFile: both] autorelease];
    PodcastEpisode *e = episode(@"b1", 1000);
    [e setFeedURL: feed];
    [player noteEpisodes: [NSArray arrayWithObject: e] ofFeed: feed atDate: [NSDate date]];
    PASS([player save], "one program keeps a show's episodes");
    [library setPlayedDate: [NSDate date] ofEpisode: e];
    PASS([library save], "the other, not having read them, a played date");
    PodcastLibrary *fresh = [[[PodcastLibrary alloc] initWithFile: both] autorelease];
    PASS([[fresh episodesOfFeed: feed] count] == 1 && [fresh playedDateOfEpisode: e] != nil, "the file keeps both");
    PASS([[library episodesOfFeed: feed] count] == 1, "the saving program has the episodes too");
    PASS([player reloadIfChanged] && [player playedDateOfEpisode: e] != nil, "the first reads the date");
  END_SET("Player and SoundLibrary at once")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
