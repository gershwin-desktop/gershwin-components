/* t_CachedDownload.m - ObjectTesting coverage for the cached download of a
   list: what a web server on the loopback address answers decides whether
   the cached copy is replaced, kept, or an error is reported.  No Internet.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BWCachedDownload.h"
#import "TestHTTPServer.h"
#include <unistd.h>

static NSString *text(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

static void put(NSString *string, NSString *path)
{
  [string writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_CachedDownload-%d", getpid()]];
  NSString *cache = [root stringByAppendingPathComponent: @"List.txt"];
  NSString *etag = [cache stringByAppendingString: @".etag"];
  __block NSString *sentEtag = nil;
  BWDownloadValidator isList = ^BOOL(NSString *path) {
    return [text(path) hasPrefix: @"list"];
  };

  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];

  TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler:
    ^NSData *(NSString *path, NSDictionary *headers) {
      NSString *match = [headers objectForKey: @"if-none-match"];
      [sentEtag release];
      sentEtag = [match copy];
      if ([path isEqual: @"/list"])
        {
          if ([match isEqual: @"\"v1\""])
            {
              return TestHTTPResponse(304, @{@"ETag": @"\"v1\""}, @"");
            }
          return TestHTTPResponse(200, @{@"ETag": @"\"v1\""}, @"list one");
        }
      if ([path isEqual: @"/newer"])
        {
          return TestHTTPResponse(200, @{@"ETag": @"\"v2\""}, @"list two");
        }
      if ([path isEqual: @"/moved"])
        {
          return TestHTTPResponse(302, @{@"Location": @"/newer", @"ETag": @"\"hop\""}, @"");
        }
      if ([path isEqual: @"/no-etag"])
        {
          return TestHTTPResponse(200, @{}, @"list without a tag");
        }
      if ([path isEqual: @"/moved-no-etag"])
        {
          return TestHTTPResponse(302, @{@"Location": @"/no-etag", @"ETag": @"\"hop\""}, @"");
        }
      if ([path isEqual: @"/empty"])
        {
          return TestHTTPResponse(200, @{@"ETag": @"\"empty\""}, @"");
        }
      if ([path isEqual: @"/invalid"])
        {
          return TestHTTPResponse(200, @{@"ETag": @"\"bad\""}, @"<html>Sign in</html>");
        }
      if ([path isEqual: @"/partial"])
        {
          return TestHTTPResponse(206, @{@"ETag": @"\"part\""}, @"list par");
        }
      return TestHTTPResponse(404, @{}, @"not found");
    }];
  NSString *base = [server base];
  NSString *message = nil;
  BWDownloadResult (^get)(NSString *, NSString *, NSString **) =
    ^BWDownloadResult(NSString *path, NSString *to, NSString **error) {
      return [BWCachedDownload downloadURLString: [base stringByAppendingString: path]
                                     toCachePath: to
                                       validator: isList
                                    errorMessage: error];
    };

  START_SET("header parsing")
    NSString *redirected = @"HTTP/1.1 302 Found\r\nETag: \"hop\"\r\n\r\n"
      @"HTTP/2 200 \r\ncontent-type: text/plain\r\netag:  W/\"abc\" \r\n\r\n";
    PASS([BWCachedDownload statusCodeFromHeaders: redirected] == 200,
         "the status of the last response counts")
    PASS_EQUAL([BWCachedDownload etagFromHeaders: redirected], @"W/\"abc\"",
               "the ETag is read in any case and trimmed")
    PASS([BWCachedDownload statusCodeFromHeaders: @"HTTP/1.1 304 Not Modified\r\n\r\n"] == 304,
         "a status with a reason is read")
    PASS([BWCachedDownload etagFromHeaders: @"HTTP/1.1 302 Found\r\nETag: \"hop\"\r\n\r\n"
                                            @"HTTP/1.1 200 OK\r\n\r\n"] == nil,
         "the ETag of a redirect is not the file's")
    PASS([BWCachedDownload statusCodeFromHeaders: nil] == 0
         && [BWCachedDownload statusCodeFromHeaders: @""] == 0
         && [BWCachedDownload statusCodeFromHeaders: @"no headers at all"] == 0,
         "without a response there is no status")
    PASS([BWCachedDownload etagFromHeaders: nil] == nil
         && [BWCachedDownload etagFromHeaders: @"HTTP/1.1 200 OK\r\n\r\n"] == nil,
         "without an ETag there is none")
  END_SET("header parsing")

  START_SET("downloaded and unchanged")
    PASS(get(@"/list", cache, &message) == BWDownloadStored && message == nil,
         "the first download is stored")
    PASS(sentEtag == nil, "the first request names no ETag")
    PASS_EQUAL(text(cache), @"list one", "the copy has the server's contents")
    PASS_EQUAL(text(etag), @"\"v1\"", "the ETag is kept beside the copy")
    PASS(get(@"/list", cache, &message) == BWDownloadUnchanged && message == nil,
         "a second request finds nothing new")
    PASS_EQUAL(sentEtag, @"\"v1\"", "the second request names the stored ETag")
    PASS_EQUAL(text(cache), @"list one", "an unchanged copy is left alone")
    PASS(get(@"/moved", cache, &message) == BWDownloadStored, "a redirect is followed")
    PASS_EQUAL(text(cache), @"list two", "a newer file replaces the copy")
    PASS_EQUAL(text(etag), @"\"v2\"", "and its ETag the old one")
  END_SET("downloaded and unchanged")

  START_SET("missing copy")
    put(@"\"v1\"", etag);
    [fm removeItemAtPath: cache error: NULL];
    PASS(get(@"/list", cache, &message) == BWDownloadStored,
         "a copy that is gone is downloaded again")
    PASS(sentEtag == nil, "the ETag of a copy that is gone is not sent")
    PASS_EQUAL(text(cache), @"list one", "the copy is back")
  END_SET("missing copy")

  START_SET("no ETag")
    put(@"\"v1\"", etag);
    PASS(get(@"/no-etag", cache, &message) == BWDownloadStored,
         "a server without ETags works")
    PASS(![fm fileExistsAtPath: etag], "the ETag of the copy it replaced is forgotten")
    PASS(get(@"/moved-no-etag", cache, &message) == BWDownloadStored
         && ![fm fileExistsAtPath: etag], "the ETag of a redirect is not stored")
  END_SET("no ETag")

  START_SET("errors")
    put(@"list kept", cache);
    put(@"\"kept\"", etag);
    PASS(get(@"/gone", cache, &message) == BWDownloadFailed, "a missing file is an error")
    PASS_EQUAL(message, @"Could not download the catalog from 127.0.0.1 (curl exit 22).",
               "404 is reported")
    PASS(get(@"/partial", cache, &message) == BWDownloadFailed, "a partial answer is an error")
    PASS_EQUAL(message, @"The catalog server returned an error (HTTP 206).", "206 is reported")
    PASS(get(@"/empty", cache, &message) == BWDownloadFailed, "an empty file is an error")
    PASS_EQUAL(message, @"The downloaded catalog is empty.", "an empty file is reported")
    PASS(get(@"/invalid", cache, &message) == BWDownloadFailed, "a wrong file is an error")
    PASS_EQUAL(message, @"The downloaded catalog is not valid.", "a wrong file is reported")
    PASS([text(cache) isEqual: @"list kept"] && [text(etag) isEqual: @"\"kept\""],
         "no error touches the copy or its ETag")
    PASS([BWCachedDownload downloadURLString: @"http://bad host/list" toCachePath: cache validator: isList
                                errorMessage: &message] == BWDownloadFailed,
         "a bad address is an error")
    PASS_EQUAL(message, @"The catalog address is invalid.", "a bad address is reported")
    PASS(get(@"/list", nil, &message) == BWDownloadFailed, "no cache path is an error")
    PASS_EQUAL(message, @"The catalog cache directory is unavailable.",
               "a missing cache path is reported")
    PASS(get(@"/list", [root stringByAppendingPathComponent: @"none/List.txt"], &message)
         == BWDownloadFailed, "a copy that cannot be written is an error")
    PASS_EQUAL(message, @"The catalog cache directory is unavailable.",
               "a copy that cannot be written is reported")
    PASS(get(@"/invalid", cache, NULL) == BWDownloadFailed, "the message is optional")
    /* .invalid never resolves (RFC 6761), as without a network. */
    PASS([BWCachedDownload downloadURLString: @"http://catalog.invalid/list" toCachePath: cache
                                   validator: isList errorMessage: &message] == BWDownloadFailed,
         "an unknown server is an error")
    PASS_EQUAL(message, @"Cannot find the server catalog.invalid. "
               @"Check that this computer is connected to the network.",
               "an unknown server is reported")
    PASS([BWCachedDownload downloadURLString: @"http://127.0.0.1:1/list" toCachePath: cache
                                   validator: isList errorMessage: &message] == BWDownloadFailed,
         "a refused connection is an error")
    PASS_EQUAL(message, @"Cannot connect to the server 127.0.0.1. "
               @"Check the network connection and try again.",
               "a refused connection is reported")
  END_SET("errors")

  [sentEtag release];
  [fm removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
