/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastOPML.m - subscriptions read from OPML files (nested, without
 * names, twice, with other outlines) and written to them, names with
 * markup characters included. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastOPML.h"
#import "Podcast.h"
#import "PodcastFeedParser.h"

static NSData *utf8(NSString *s)
{
  return [s dataUsingEncoding: NSUTF8StringEncoding];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("import")
    NSArray *shows = [PodcastOPML podcastsInData: utf8(
      @"<?xml version=\"1.0\"?><opml version=\"2.0\"><head><title>Mine</title></head><body>"
      @"<outline text=\"Water Talk\" type=\"rss\" xmlUrl=\"https://example.com/water.xml\"/>"
      @"<outline text=\"Science\">"
      @"  <outline title=\"Star Hour\" xmlUrl=\"https://example.org/stars.rss\" htmlUrl=\"https://example.org\"/>"
      @"  <outline xmlUrl=\"https://example.net/nameless\"/>"
      @"</outline>"
      @"<outline text=\"Again\" xmlUrl=\"https://example.com/water.xml\"/>"
      @"<outline text=\"Just a link\" htmlUrl=\"https://example.com\"/>"
      @"<outline text=\"Bad\" xmlUrl=\"javascript:alert(1)\"/>"
      @"<outline text=\"Old style\" xmlUrl=\"feed://example.com/old.xml\"/>"
      @"</body></opml>")];
    PASS([shows count] == 4, "four shows, each once, only feeds");
    PASS_EQUAL([[shows objectAtIndex: 3] feedURL], @"http://example.com/old.xml", "feed addresses as subscribed");
    PASS_EQUAL([[shows objectAtIndex: 0] name], @"Water Talk", "named by text");
    PASS_EQUAL([[shows objectAtIndex: 0] feedURL], @"https://example.com/water.xml", "with the feed");
    PASS_EQUAL([[shows objectAtIndex: 1] name], @"Star Hour", "or by title, nested");
    PASS_EQUAL([[shows objectAtIndex: 2] name], @"https://example.net/nameless", "or by the address");
    PASS([PodcastOPML podcastsInData: utf8(@"<rss><channel/></rss>")] == nil, "not OPML");
    PASS([PodcastOPML podcastsInData: utf8(@"no xml at all")] == nil, "not XML");
    PASS([[PodcastOPML podcastsInData: utf8(@"<opml><body/></opml>")] count] == 0, "OPML without shows");
  END_SET("import")

  START_SET("broken files")
    PASS([PodcastOPML podcastsInData: utf8(@"<opml version=\"2.0\"><body><outline text=\"x\" "
                                          @"xmlUrl=\"http://127.0.0.1/feeds/main.xml\">")] == nil,
         "an OPML file cut off is refused, not read up to where it breaks");
    PASS([PodcastOPML podcastsInData: utf8(@"<opml><body><outline text=\"a\" xmlUrl=\"https://e.com/a\"/></bod></opml>")] == nil,
         "nor one whose tags do not match");
  END_SET("broken files")

  START_SET("names from the feed")
    Podcast *imported = [[[Podcast alloc] init] autorelease];
    [imported setName: @"x"];
    [imported setFeedURL: @"https://example.com/water.xml"];
    PodcastFeed *feed = [[[PodcastFeed alloc] init] autorelease];
    [feed setTitle: @"Water Talk"];
    [feed setAuthor: @"River People"];
    [feed setImageURL: @"https://example.com/water.png"];
    PASS([imported takeDetailsOfFeed: feed], "a show read for the first time changes");
    PASS_EQUAL([imported name], @"Water Talk", "it is named as the feed names itself");
    PASS_EQUAL([imported artistName], @"River People", "with the feed's author");
    PASS_EQUAL([imported artworkURL], @"https://example.com/water.png", "and picture");
    PASS(![imported takeDetailsOfFeed: feed], "read again, nothing changes");
    [imported setArtworkURL: @"https://directory.example.com/large.jpg"];
    PASS(![imported takeDetailsOfFeed: feed]
         && [[imported artworkURL] isEqual: @"https://directory.example.com/large.jpg"],
         "a picture it has is kept");
    PodcastFeed *nameless = [[[PodcastFeed alloc] init] autorelease];
    PASS(![imported takeDetailsOfFeed: nameless] && [[imported name] isEqual: @"Water Talk"],
         "a feed without a title leaves the name");
  END_SET("names from the feed")

  START_SET("export")
    Podcast *a = [[[Podcast alloc] init] autorelease];
    [a setName: @"Tom & \"Jerry\" <Show>"];
    [a setFeedURL: @"https://example.com/feed?a=1&b=2"];
    Podcast *b = [[[Podcast alloc] init] autorelease];
    [b setName: @"Caf\u00e9 Hour"];
    [b setFeedURL: @"https://example.org/cafe.xml"];
    NSData *data = [PodcastOPML dataWithPodcasts: [NSArray arrayWithObjects: a, b, nil] title: @"My Podcasts"];
    NSString *text = [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
    PASS([text hasPrefix: @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>"], "an XML file");
    PASS([text rangeOfString: @"<title>My Podcasts</title>"].location != NSNotFound, "with its title");
    PASS([text rangeOfString: @"Tom &amp; &quot;Jerry&quot; &lt;Show&gt;"].location != NSNotFound, "names escaped");
    NSArray *back = [PodcastOPML podcastsInData: data];
    PASS([back count] == 2, "read back");
    PASS_EQUAL([[back objectAtIndex: 0] name], @"Tom & \"Jerry\" <Show>", "the same name");
    PASS_EQUAL([[back objectAtIndex: 0] feedURL], @"https://example.com/feed?a=1&b=2", "the same feed");
    PASS_EQUAL([[back objectAtIndex: 1] name], @"Caf\u00e9 Hour", "other letters kept");
  END_SET("export")

  [arp release];
  return 0;
}
