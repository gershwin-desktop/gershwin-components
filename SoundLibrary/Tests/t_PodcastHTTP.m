/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastHTTP.m - feeds asked for from a real web server on the
 * loopback address: answers the GNUstep base library's own connections
 * get wrong (304, redirects), what the person is told when a server
 * fails, and where relative addresses lead.  No Internet. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TestHTTPServer.h"
#import "PodcastFeedParser.h"
#import "PodcastEpisode.h"
#import "PodcastLibrary.h"
#import "PodcastHTTP.h"

static NSString *rssWith(NSString *title, NSString *items)
{
  return [NSString stringWithFormat: @"<?xml version=\"1.0\"?><rss version=\"2.0\"><channel>"
    @"<title>%@</title>%@</channel></rss>", title, items];
}

static NSString *item(NSString *guid, NSString *url)
{
  return [NSString stringWithFormat: @"<item><title>%@</title><guid>%@</guid>"
    @"<enclosure url=\"%@\" type=\"audio/mpeg\"/></item>", guid, guid, url];
}

/// Asks the way the programs do and waits for the answer on the run loop
static PodcastFeedFetch *fetch(NSString *url, NSString *etag)
{
  __block PodcastFeedFetch *result = nil;
  [PodcastFeedParser fetchFeedURL: url etag: etag lastModified: nil completion: ^(PodcastFeedFetch *r) {
    result = [r retain];
  }];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 20];
  while (result == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  }
  return [result autorelease];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *feed = rssWith(@"Loopback Show", item(@"lb-1", @"http://127.0.0.1/1.mp3"));
  TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler: ^NSData *(NSString *path, NSDictionary *h) {
    if ([path isEqual: @"/feed.xml"]) {
      if ([[h objectForKey: @"if-none-match"] isEqual: @"\"v1\""]) {
        return TestHTTPResponse(304, [NSDictionary dictionaryWithObject: @"\"v1\"" forKey: @"ETag"], @"");
      }
      return TestHTTPResponse(200, [NSDictionary dictionaryWithObject: @"\"v1\"" forKey: @"ETag"], feed);
    }
    if ([path isEqual: @"/old/relative.xml"]) {
      return TestHTTPResponse(301, [NSDictionary dictionaryWithObject: @"/feeds/relative.xml" forKey: @"Location"], @"");
    }
    if ([path isEqual: @"/feeds/relative.xml"]) {
      return TestHTTPResponse(200, nil, [NSString stringWithFormat:
        @"<?xml version=\"1.0\"?><rss version=\"2.0\" xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\">"
        @"<channel><title>Relative</title><itunes:image href=\"art/cover.png\"/>%@%@</channel></rss>",
        item(@"rel-1", @"../media/ep6.mp3"), item(@"rel-2", @"/media/ep7.mp3")]);
    }
    if ([path isEqual: @"/moved/feed.xml"]) {
      return TestHTTPResponse(301, [NSDictionary dictionaryWithObject: @"/feed.xml" forKey: @"Location"], @"");
    }
    if ([path isEqual: @"/moved/sibling.xml"]) {
      return TestHTTPResponse(302, [NSDictionary dictionaryWithObject: @"../feed.xml" forKey: @"Location"], @"");
    }
    return TestHTTPResponse(404, nil, @"");
  }];
  NSString *base = [server base];

  START_SET("a feed that did not change")
    PodcastFeedFetch *first = fetch([base stringByAppendingString: @"/feed.xml"], nil);
    PASS([first outcome] == PodcastFetchRead && [[[first feed] episodes] count] == 1, "read the first time");
    PASS_EQUAL([first etag], @"\"v1\"", "with its ETag");
    PodcastFeedFetch *again = fetch([base stringByAppendingString: @"/feed.xml"], [first etag]);
    PASS([again outcome] == PodcastFetchUnchanged, "304 means nothing new, not a failure (%d, %s)",
         (int)[again outcome], [[again errorText] UTF8String]);
    PASS([again errorText] == nil, "and no error to show");
    PodcastLibrary *library = [[[PodcastLibrary alloc] initWithFile: nil] autorelease];
    NSString *url = [base stringByAppendingString: @"/feed.xml"];
    [library noteFetch: first ofFeed: url atDate: [NSDate date]];
    [library noteFetch: again ofFeed: url atDate: [NSDate date]];
    PASS([library errorOfFeed: url] == nil, "the show keeps no error");
    PASS([[library episodesOfFeed: url] count] == 1, "and its episodes");
  END_SET("a feed that did not change")

  START_SET("feeds that moved")
    PodcastFeedFetch *moved = fetch([base stringByAppendingString: @"/moved/feed.xml"], nil);
    PASS([moved outcome] == PodcastFetchRead && [[[moved feed] title] isEqual: @"Loopback Show"],
         "a 301 to a relative address is followed (%s)", [[moved errorText] UTF8String]);
    PodcastFeedFetch *sibling = fetch([base stringByAppendingString: @"/moved/sibling.xml"], nil);
    PASS([sibling outcome] == PodcastFetchRead, "a 302 to ../ too");

    // What a connection's delegate is handed for such a redirect: the
    // address alone, without the server it is on
    NSHTTPURLResponse *redirect = [[[NSHTTPURLResponse alloc]
      initWithURL: [NSURL URLWithString: @"http://example.com/shows/a/old.mp3"] statusCode: 301
      HTTPVersion: @"HTTP/1.1" headerFields: [NSDictionary dictionaryWithObject: @"../b/new.mp3" forKey: @"Location"]] autorelease];
    NSURLRequest *broken = [NSURLRequest requestWithURL: [NSURL URLWithString: @"../b/new.mp3"]];
    NSURLRequest *fixed = PodcastRedirectRequest(broken, redirect);
    PASS_EQUAL([[fixed URL] absoluteString], @"http://example.com/shows/b/new.mp3",
               "a redirect is resolved against the address that answered");
    NSURLRequest *whole = [NSURLRequest requestWithURL: [NSURL URLWithString: @"https://cdn.example.org/x.mp3"]];
    PASS_EQUAL([[PodcastRedirectRequest(whole, redirect) URL] absoluteString], @"https://cdn.example.org/x.mp3",
               "a whole address stays");
    PASS(PodcastRedirectRequest(whole, nil) == whole, "a request that is no redirect stays");
  END_SET("feeds that moved")

  START_SET("relative addresses in a feed")
    PodcastFeedFetch *rel = fetch([base stringByAppendingString: @"/old/relative.xml"], nil);
    NSArray *episodes = [[rel feed] episodes];
    PASS([episodes count] == 2, "both episodes");
    PASS_EQUAL([[episodes firstObject] streamURL], [base stringByAppendingString: @"/media/ep6.mp3"],
               "../ is taken from where the feed was found, after the redirect");
    PASS_EQUAL([[episodes lastObject] streamURL], [base stringByAppendingString: @"/media/ep7.mp3"],
               "/ from its server");
    PASS_EQUAL([[rel feed] imageURL], [base stringByAppendingString: @"/feeds/art/cover.png"], "the picture too");
    PodcastFeed *plain = [PodcastFeedParser feedWithData: [[NSString stringWithFormat:
      @"<rss><channel><title>T</title>%@</channel></rss>", item(@"a", @"media/a.mp3")]
      dataUsingEncoding: NSUTF8StringEncoding] baseURL: [NSURL URLWithString: @"https://example.com/pod/feed.rss"]];
    PASS_EQUAL([[[plain episodes] firstObject] streamURL], @"https://example.com/pod/media/a.mp3",
               "a feed read with the address it came from");
    PodcastFeed *whole = [PodcastFeedParser feedWithData: [[NSString stringWithFormat:
      @"<rss><channel><title>T</title>%@</channel></rss>", item(@"a", @"https://cdn.example.org/a.mp3")]
      dataUsingEncoding: NSUTF8StringEncoding] baseURL: [NSURL URLWithString: @"https://example.com/pod/feed.rss"]];
    PASS_EQUAL([[[whole episodes] firstObject] streamURL], @"https://cdn.example.org/a.mp3",
               "whole addresses stay as they are");
  END_SET("relative addresses in a feed")

  START_SET("what a person is told")
    PodcastFeedFetch *refused = fetch(@"http://127.0.0.1:1/feed.xml", nil);
    PASS([refused outcome] == PodcastFetchFailed, "no server: failed");
    PASS([[refused errorText] rangeOfString: @"Domain"].location == NSNotFound
         && [[refused errorText] rangeOfString: @"Code="].location == NSNotFound,
         "said in words, not as an error domain (%s)", [[refused errorText] UTF8String]);
    PASS_EQUAL(PodcastNetworkErrorText([NSError errorWithDomain: NSURLErrorDomain code: NSURLErrorTimedOut userInfo: nil]),
               @"The server did not answer.", "a server that does not answer");
    PASS_EQUAL(PodcastNetworkErrorText([NSError errorWithDomain: NSURLErrorDomain code: NSURLErrorCannotFindHost userInfo: nil]),
               @"The server could not be found.", "a server that is not there");
    PASS_EQUAL(PodcastNetworkErrorText([NSError errorWithDomain: NSURLErrorDomain code: NSURLErrorNotConnectedToInternet userInfo: nil]),
               @"This computer is not connected to the Internet.", "no connection at all");
    PASS_EQUAL(PodcastNetworkErrorText([NSError errorWithDomain: @"Invalid redirect request" code: 0 userInfo: nil]),
               @"The connection to the server failed.", "anything else in plain words too");
    PodcastLibrary *library = [[[PodcastLibrary alloc] initWithFile: nil] autorelease];
    PodcastFeedFetch *old = [[[PodcastFeedFetch alloc] init] autorelease];
    [old setErrorText: @"Error Domain=Invalid redirect request Code=0"];
    [library noteFetch: old ofFeed: @"http://example.com/f.xml" atDate: [NSDate date]];
    PASS([[library errorOfFeed: @"http://example.com/f.xml"] rangeOfString: @"Domain"].location == NSNotFound,
         "an error kept from before is not shown as it was written");
  END_SET("what a person is told")

  [server release];
  [arp release];
  return 0;
}
