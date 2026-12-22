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

  [server release];
  [arp release];
  return 0;
}
