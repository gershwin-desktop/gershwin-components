/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLPodcastDownloads.m - downloaded episodes and their files, new
 * episodes told apart from those seen, names of the files, and the
 * unplayed count.  Works in a scratch folder. */

#import <Foundation/Foundation.h>
#include <unistd.h>
#import "Testing.h"
#import "SLPodcastDownloads.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_SLPodcastDownloads-%d", (int)getpid()]];
  NSString *folder = [dir stringByAppendingPathComponent: @"Podcasts"];
  NSString *list = [dir stringByAppendingPathComponent: @"Podcasts.plist"];
  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];

  START_SET("new episodes")
    SLPodcastDownloads *d = [[[SLPodcastDownloads alloc] initWithFile: list folder: folder] autorelease];
    NSArray *first = [NSArray arrayWithObjects: @"e3", @"e2", @"e1", nil];
    PASS_EQUAL([d noteEpisodes: first ofFeed: @"feed" limit: 3], [NSArray arrayWithObject: @"e3"],
               "a feed seen for the first time gives its latest episode only");
    PASS_EQUAL([d noteEpisodes: first ofFeed: @"feed" limit: 3], [NSArray array],
               "nothing new the second time");
    NSArray *later = [NSArray arrayWithObjects: @"e6", @"e5", @"e4", @"e3", @"e2", @"e1", nil];
    PASS_EQUAL([d noteEpisodes: later ofFeed: @"feed" limit: 2],
               ([NSArray arrayWithObjects: @"e6", @"e5", nil]),
               "new episodes, newest first, no more than the limit");
    PASS_EQUAL([d noteEpisodes: later ofFeed: @"feed" limit: 2], [NSArray array],
               "those beyond the limit count as seen too");
    PASS_EQUAL([d noteEpisodes: [NSArray array] ofFeed: @"other" limit: 2], [NSArray array],
               "an empty feed gives nothing");
    [d save];
  END_SET("new episodes")

  START_SET("files")
    SLPodcastDownloads *d = [[[SLPodcastDownloads alloc] initWithFile: list folder: folder] autorelease];
    NSString *p = [d pathForEpisodeTitled: @"Part 1: Rivers/Lakes" show: @"Water Talk"
                                      URL: @"https://example.com/media/ep1.MP3?x=1" mimeType: @"audio/mpeg"];
    PASS([p hasPrefix: [folder stringByAppendingPathComponent: @"Water Talk/"]], "a folder per podcast (%s)",
         [p UTF8String]);
    PASS([[p pathExtension] isEqual: @"mp3"], "the extension of the address, in lowercase");
    PASS([[[p lastPathComponent] stringByDeletingPathExtension] rangeOfString: @"/"].location == NSNotFound,
         "the title made fit for a file name");
    NSString *q = [d pathForEpisodeTitled: @"Live" show: @"Water Talk"
                                      URL: @"https://example.com/stream" mimeType: @"audio/x-m4a"];
    PASS([[q pathExtension] isEqual: @"m4a"], "the type when the address has no extension");
    [fm createDirectoryAtPath: [p stringByDeletingLastPathComponent] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [@"sound" writeToFile: p atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    [d setFile: p ofEpisode: @"e6"];
    PASS_EQUAL([d fileOfEpisode: @"e6"], p, "a downloaded episode has its file");
    PASS(![[d pathForEpisodeTitled: @"Part 1: Rivers/Lakes" show: @"Water Talk"
                               URL: @"https://example.com/media/ep1.mp3" mimeType: nil] isEqual: p],
         "a second episode of the same name gets a name of its own");
    PASS([d fileOfEpisode: @"e5"] == nil, "one not downloaded has none");
    PASS([d save], "the list is saved");

    SLPodcastDownloads *again = [[[SLPodcastDownloads alloc] initWithFile: list folder: folder] autorelease];
    PASS_EQUAL([again fileOfEpisode: @"e6"], p, "downloads are remembered");
    NSArray *known = [NSArray arrayWithObjects: @"e6", @"e5", nil];
    PASS_EQUAL([again noteEpisodes: known ofFeed: @"feed" limit: 3], [NSArray array],
               "and so are the episodes seen");
    [fm removeItemAtPath: p error: NULL];
    PASS([again fileOfEpisode: @"e6"] == nil, "a file that is gone counts as not downloaded");
    [again forgetEpisode: @"e6"];
    PASS([[again files] count] == 0, "a download can be forgotten");
  END_SET("files")

  START_SET("the title of a feed")
    NSString *rss = @"<?xml version=\"1.0\"?><rss version=\"2.0\"><channel>"
      @"<image><title>Logo</title></image><title> Water Talk </title>"
      @"<item><title>Episode 1</title></item></channel></rss>";
    PASS_EQUAL(SLFeedTitle([rss dataUsingEncoding: NSUTF8StringEncoding]), @"Water Talk",
               "the channel's title, not the picture's, trimmed");
    NSString *late = @"<rss><channel><item><title>Episode 1</title></item>"
      @"<title><![CDATA[Late & Loud]]></title></channel></rss>";
    PASS_EQUAL(SLFeedTitle([late dataUsingEncoding: NSUTF8StringEncoding]), @"Late & Loud",
               "also after the items, and from CDATA");
    NSString *atom = @"<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Atom Show</title>"
      @"<entry><title>One</title></entry></feed>";
    PASS_EQUAL(SLFeedTitle([atom dataUsingEncoding: NSUTF8StringEncoding]), @"Atom Show", "an Atom feed");
    PASS(SLFeedTitle([@"not a feed" dataUsingEncoding: NSUTF8StringEncoding]) == nil, "no title, nil");
    PASS(SLFeedTitle(nil) == nil, "no data, nil");
  END_SET("the title of a feed")

  START_SET("the picture of a feed")
    NSString *both = @"<?xml version=\"1.0\"?><rss version=\"2.0\" "
      @"xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\"><channel><title>Show</title>"
      @"<image><url> http://example.com/small.png </url></image>"
      @"<itunes:image href=\"http://example.com/large.jpg\"/>"
      @"<item><itunes:image href=\"http://example.com/episode.jpg\"/></item></channel></rss>";
    PASS_EQUAL(SLFeedImageURL([both dataUsingEncoding: NSUTF8StringEncoding]),
               @"http://example.com/large.jpg", "the large picture wins");
    NSString *plain = @"<rss><channel><title>Show</title><item><image><url>http://x/ep.png</url></image>"
      @"</item><image><url>http://example.com/logo.png</url></image></channel></rss>";
    PASS_EQUAL(SLFeedImageURL([plain dataUsingEncoding: NSUTF8StringEncoding]),
               @"http://example.com/logo.png", "the channel's image url, trimmed, not an episode's");
    NSString *none = @"<rss><channel><title>Show</title><item><itunes:image href=\"http://x/e.jpg\"/>"
      @"</item></channel></rss>";
    PASS(SLFeedImageURL([none dataUsingEncoding: NSUTF8StringEncoding]) == nil,
         "an episode's picture is not the podcast's");
    PASS(SLFeedImageURL(nil) == nil, "no data, nil");
    NSString *a = SLPodcastArtworkFileName(@"https://example.com/feed.xml");
    PASS_EQUAL(a, SLPodcastArtworkFileName(@"https://example.com/feed.xml"), "the same feed, the same file");
    PASS(![a isEqual: SLPodcastArtworkFileName(@"https://example.com/other.xml")], "another feed, another file");
    PASS([a rangeOfString: @"/"].location == NSNotFound && [a hasSuffix: @".image"], "a plain file name");
  END_SET("the picture of a feed")

  START_SET("unplayed")
    NSSet *played = [NSSet setWithObjects: @"a", @"c", nil];
    PASS(SLUnplayedCount([NSArray arrayWithObjects: @"a", @"b", @"c", @"d", nil],
                         ^BOOL(NSString *e) { return [played containsObject: e]; }) == 2,
         "episodes not played are counted");
  END_SET("unplayed")

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
