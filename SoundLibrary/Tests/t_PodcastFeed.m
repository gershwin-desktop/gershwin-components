/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastFeed.m - what Player's shared feed reader tells about a show
 * before it is subscribed to: whether the data is a feed at all, the
 * show's title, author and picture, the episodes' sizes and notes, the
 * addresses people type, and conditional requests that make an
 * unchanged feed cheap.  No network: answers are made up in memory. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastFeedParser.h"
#import "PodcastEpisode.h"
#import "PodcastChapter.h"

static NSData *dataOf(NSString *s)
{
  return [s dataUsingEncoding: NSUTF8StringEncoding];
}

static NSHTTPURLResponse *answer(NSInteger status, NSDictionary *headers)
{
  return [[[NSHTTPURLResponse alloc] initWithURL: [NSURL URLWithString: @"https://example.com/feed.xml"]
                                      statusCode: status HTTPVersion: @"HTTP/1.1"
                                    headerFields: headers] autorelease];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *rss = @"<?xml version=\"1.0\"?><rss version=\"2.0\" "
    @"xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\" "
    @"xmlns:content=\"http://purl.org/rss/1.0/modules/content/\"><channel>"
    @"<image><title>Logo</title><url> http://example.com/small.png </url><link>http://x/</link></image>"
    @"<title> Water Talk </title><link>https://example.com/</link>"
    @"<itunes:author>River People</itunes:author>"
    @"<description>Everything about water</description>"
    @"<itunes:image href=\"http://example.com/large.jpg\"/>"
    @"<item><title>Episode 1</title><guid>w1</guid><link>https://example.com/1</link>"
    @"<content:encoded><![CDATA[<p>Rich <a href=\"https://example.com/n\">notes</a></p>]]></content:encoded>"
    @"<description>Plain notes</description>"
    @"<itunes:image href=\"http://example.com/episode.jpg\"/>"
    @"<enclosure url=\"https://example.com/1.mp3\" length=\"1234567\" type=\"audio/mpeg\"/></item>"
    @"<item><title>Episode 2</title><itunes:duration>1:02:03</itunes:duration>"
    @"<description>Only a description</description>"
    @"<enclosure url=\"https://example.com/2.mp3\" type=\"audio/mpeg\"/></item>"
    @"</channel></rss>";

  START_SET("the show of a feed")
    PodcastFeed *feed = [PodcastFeedParser feedWithData: dataOf(rss)];
    PASS(feed != nil, "an RSS document is a feed");
    PASS_EQUAL([feed title], @"Water Talk", "the channel's title, not the picture's, trimmed");
    PASS_EQUAL([feed author], @"River People", "the author");
    PASS_EQUAL([feed imageURL], @"http://example.com/large.jpg", "the large picture wins");
    PASS_EQUAL([feed link], @"https://example.com/", "the show's page, not the picture's link");
    PASS_EQUAL([feed summary], @"Everything about water", "what the show is about");
    PASS([[feed episodes] count] == 2, "both episodes");
    NSString *plain = @"<rss><channel><title>Show</title><item><image><url>http://x/ep.png</url></image>"
      @"<enclosure url=\"http://x/1.mp3\"/></item><image><url>http://example.com/logo.png</url></image>"
      @"<title>Late title</title></channel></rss>";
    PodcastFeed *other = [PodcastFeedParser feedWithData: dataOf(plain)];
    PASS_EQUAL([other imageURL], @"http://example.com/logo.png", "else the channel's image url, not an episode's");
    PASS_EQUAL([other title], @"Show", "the first title of the channel");
    NSString *late = @"<rss><channel><item><title>Episode 1</title></item>"
      @"<title><![CDATA[Late & Loud]]></title></channel></rss>";
    PASS_EQUAL([[PodcastFeedParser feedWithData: dataOf(late)] title], @"Late & Loud",
               "a title after the items, from CDATA");
  END_SET("the show of a feed")

  START_SET("what is not a feed")
    PASS([PodcastFeedParser feedWithData: dataOf(@"<html><body><p>Not found</p></body></html>")] == nil,
         "a web page is not a feed");
    PASS([PodcastFeedParser feedWithData: dataOf(@"not a feed at all")] == nil, "text is not a feed");
    PASS([PodcastFeedParser feedWithData: nil] == nil, "nothing is not a feed");
    PASS([PodcastFeedParser feedWithData: dataOf(@"<rss><channel><title>Quiet</title></channel></rss>")] != nil,
         "a feed without episodes yet is still a feed");
    PASS([PodcastFeedParser feedWithData: dataOf(@"<?xml version=\"1.0\"?><rss version=\"2.0\"><channel>"
                                                 @"<title>Broken<item><title>x</title></channel>")] == nil,
         "a feed whose XML is broken is not read");
    NSString *cut = [rss substringToIndex: [rss length] - 40];
    PASS([PodcastFeedParser feedWithData: dataOf(cut)] == nil, "nor one cut off before its end");
    PodcastFeedFetch *damaged = [PodcastFeedParser fetchResultWithData: dataOf(cut)
                                                              response: answer(200, nil) error: nil];
    PASS([damaged outcome] == PodcastFetchFailed
         && [[damaged errorText] isEqual: @"The feed is damaged and cannot be read."],
         "and that is what the person is told (%s)", [[damaged errorText] UTF8String]);
  END_SET("what is not a feed")

  START_SET("Atom feeds")
    NSString *atom = @"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
      @"<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Atom Show</title><id>urn:show</id>"
      @"<author><name>Atom People</name></author><logo>https://example.com/logo.png</logo>"
      @"<link rel=\"alternate\" href=\"https://example.com/show\"/><subtitle>About atoms</subtitle>"
      @"<updated>2026-12-21T10:00:00Z</updated>"
      @"<entry><title>Atom Episode One</title><id>urn:show:1</id><published>2026-12-21T10:00:00Z</published>"
      @"<updated>2026-12-22T10:00:00Z</updated>"
      @"<link rel=\"alternate\" href=\"https://example.com/show/1\"/>"
      @"<link rel=\"enclosure\" type=\"audio/mpeg\" href=\"https://example.com/1.mp3\" length=\"240344\"/>"
      @"<summary>Atom notes</summary><content type=\"html\">&lt;p&gt;Rich atom notes&lt;/p&gt;</content></entry>"
      @"<entry><title>Only a page</title><id>urn:show:2</id><link href=\"https://example.com/show/2\"/></entry>"
      @"</feed>";
    PodcastFeed *af = [PodcastFeedParser feedWithData: dataOf(atom)];
    PASS(af != nil, "an Atom feed is a feed");
    PASS_EQUAL([af title], @"Atom Show", "its title, not an entry's");
    PASS_EQUAL([af author], @"Atom People", "its author");
    PASS_EQUAL([af imageURL], @"https://example.com/logo.png", "its picture");
    PASS_EQUAL([af link], @"https://example.com/show", "its page");
    PASS_EQUAL([af summary], @"About atoms", "what it is about");
    PASS([[af episodes] count] == 1, "entries with an enclosure link are episodes, others are not");
    PodcastEpisode *ae = [[af episodes] firstObject];
    PASS_EQUAL([ae title], @"Atom Episode One", "the entry's title");
    PASS_EQUAL([ae streamURL], @"https://example.com/1.mp3", "the enclosure to play");
    PASS_EQUAL([ae mimeType], @"audio/mpeg", "its type");
    PASS([ae enclosureLength] == 240344, "its size");
    PASS_EQUAL([ae guid], @"urn:show:1", "the entry's id identifies it");
    PASS([[ae pubDate] timeIntervalSince1970] == 1797847200.0, "published, as the date (%f)",
         [[ae pubDate] timeIntervalSince1970]);
    PASS_EQUAL([ae link], @"https://example.com/show/1", "its page");
    PASS_EQUAL([ae notesHTML], @"<p>Rich atom notes</p>", "the content as notes");
    PASS_EQUAL([ae summary], @"Atom notes", "the summary");
  END_SET("Atom feeds")

  START_SET("episodes")
    NSArray *episodes = [[PodcastFeedParser feedWithData: dataOf(rss)] episodes];
    PodcastEpisode *one = [episodes objectAtIndex: 0];
    PodcastEpisode *two = [episodes objectAtIndex: 1];
    PASS([one enclosureLength] == 1234567, "the size of the file");
    PASS_EQUAL([one link], @"https://example.com/1", "the episode's page");
    PASS_EQUAL([one notesHTML], @"<p>Rich <a href=\"https://example.com/n\">notes</a></p>",
               "the richest notes win, whatever their order");
    PASS_EQUAL([one summary], @"Plain notes", "the summary stays the plain one");
    PASS_EQUAL([two notesHTML], @"Only a description", "else the description");
    PASS_EQUAL([one identifier], @"w1", "known by the guid");
    PASS_EQUAL([two identifier], @"https://example.com/2.mp3", "else by the address");
    PASS([two durationSeconds] == 3723, "H:MM:SS in seconds");

    [two setChapters: [NSArray arrayWithObject:
      [[[PodcastChapter alloc] initWithTitle: @"Intro" startTime: 12.5] autorelease]]];
    [two setPubDate: [NSDate dateWithTimeIntervalSince1970: 1700000000]];
    PodcastEpisode *back = [PodcastEpisode episodeWithPropertyList: [two propertyList]];
    PASS_EQUAL([back title], @"Episode 2", "an episode kept and read back");
    PASS_EQUAL([back pubDate], [two pubDate], "its date");
    PASS_EQUAL([back notesHTML], @"Only a description", "its notes");
    PASS([[back chapters] count] == 1 && [[[back chapters] objectAtIndex: 0] startTime] == 12.5,
         "its chapters");
    PodcastEpisode *rich = [PodcastEpisode episodeWithPropertyList: [one propertyList]];
    PASS([rich enclosureLength] == 1234567 && [[rich notesHTML] hasPrefix: @"<p>"], "size and rich notes");
    PASS([PodcastEpisode episodeWithPropertyList: [NSDictionary dictionaryWithObject: @"x" forKey: @"title"]] == nil,
         "nothing to play, no episode");
  END_SET("episodes")

  START_SET("addresses people type")
    PASS_EQUAL(PodcastFeedAddress(@" https://example.com/feed.xml \n"), @"https://example.com/feed.xml",
               "spaces around go");
    PASS_EQUAL(PodcastFeedAddress(@"example.com/feed"), @"https://example.com/feed", "no scheme, https");
    PASS_EQUAL(PodcastFeedAddress(@"feed://example.com/rss"), @"http://example.com/rss", "feed:// is http");
    PASS_EQUAL(PodcastFeedAddress(@"feed:https://example.com/rss"), @"https://example.com/rss",
               "feed: before an address");
    PASS_EQUAL(PodcastFeedAddress(@"itpc://example.com/rss"), @"http://example.com/rss", "itpc://");
    PASS_EQUAL(PodcastFeedAddress(@"pcast://example.com/rss"), @"http://example.com/rss", "pcast://");
    PASS_EQUAL(PodcastFeedAddress(@"file:///tmp/feed.xml"), @"file:///tmp/feed.xml", "a file");
    PASS(PodcastFeedAddress(@"") == nil, "nothing");
    PASS(PodcastFeedAddress(@"ftp://example.com/feed") == nil, "only the web and files");
    PASS(PodcastFeedAddress(@"two words") == nil, "words are no address");
  END_SET("addresses people type")

  START_SET("conditional requests")
    NSURLRequest *first = [PodcastFeedParser requestForFeedURL: @"https://example.com/feed.xml"
                                                          etag: nil lastModified: nil];
    PASS([first valueForHTTPHeaderField: @"If-None-Match"] == nil
         && [first valueForHTTPHeaderField: @"If-Modified-Since"] == nil, "the first time, unconditional");
    NSURLRequest *again = [PodcastFeedParser requestForFeedURL: @"https://example.com/feed.xml"
                                                          etag: @"\"v7\""
                                                  lastModified: @"Tue, 01 Oct 2024 12:00:00 GMT"];
    PASS_EQUAL([again valueForHTTPHeaderField: @"If-None-Match"], @"\"v7\"", "then with the ETag");
    PASS_EQUAL([again valueForHTTPHeaderField: @"If-Modified-Since"], @"Tue, 01 Oct 2024 12:00:00 GMT",
               "and the date of the last change");

    PodcastFeedFetch *unchanged = [PodcastFeedParser fetchResultWithData: [NSData data]
                                                                response: answer(304, nil) error: nil];
    PASS([unchanged outcome] == PodcastFetchUnchanged, "304: not changed, nothing to read");
    PodcastFeedFetch *read = [PodcastFeedParser fetchResultWithData: dataOf(rss)
      response: answer(200, [NSDictionary dictionaryWithObjectsAndKeys: @"\"v8\"", @"etag",
                              @"Wed, 02 Oct 2024 12:00:00 GMT", @"Last-Modified", nil]) error: nil];
    PASS([read outcome] == PodcastFetchRead && [[[read feed] episodes] count] == 2, "200: the feed");
    PASS_EQUAL([read etag], @"\"v8\"", "its ETag, whatever the case of the header's name");
    PASS_EQUAL([read lastModified], @"Wed, 02 Oct 2024 12:00:00 GMT", "its date");
    PodcastFeedFetch *gone = [PodcastFeedParser fetchResultWithData: dataOf(@"<html/>")
                                                           response: answer(404, nil) error: nil];
    PASS([gone outcome] == PodcastFetchFailed && [[gone errorText] rangeOfString: @"404"].location != NSNotFound,
         "404: failed, and says so");
    PodcastFeedFetch *page = [PodcastFeedParser fetchResultWithData: dataOf(@"<html><body/></html>")
                                                           response: answer(200, nil) error: nil];
    PASS([page outcome] == PodcastFetchFailed && [[page errorText] length] > 0, "a web page: failed");
    NSError *offline = [NSError errorWithDomain: @"test" code: 1 userInfo:
      [NSDictionary dictionaryWithObject: @"No connection" forKey: NSLocalizedDescriptionKey]];
    PodcastFeedFetch *none = [PodcastFeedParser fetchResultWithData: nil response: nil error: offline];
    PASS([none outcome] == PodcastFetchFailed && [[none errorText] isEqual: @"The connection to the server failed."],
         "no answer: the reason");
  END_SET("conditional requests")

  [arp release];
  return 0;
}
