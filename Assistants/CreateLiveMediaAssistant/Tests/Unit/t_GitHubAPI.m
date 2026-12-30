/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_GitHubAPI.m - an answer of the releases API either becomes a list of
 * releases or an error the image page can show: a refused request (rate
 * limit) is told apart from a broken answer.  Headless, no network. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CLMGitHubAPI.h"

static NSData *JSON(NSString *text)
{
  return [text dataUsingEncoding: NSUTF8StringEncoding];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *list = @"[{\"tag_name\":\"v1\",\"name\":\"One\",\"prerelease\":false,"
    "\"html_url\":\"https://example.org/v1\",\"assets\":[{\"name\":\"one.iso\","
    "\"browser_download_url\":\"https://example.org/one.iso\",\"size\":42}]},"
    "{\"tag_name\":\"v2-test\",\"name\":\"Two\",\"prerelease\":true,"
    "\"html_url\":\"https://example.org/v2\",\"assets\":[]}]";

  START_SET("release list")
    NSError *error = nil;
    NSArray *releases = [CLMGitHubAPI releasesFromResponseData: JSON(list)
                                                    statusCode: 200
                                            includePrereleases: NO
                                                         error: &error];
    PASS([releases count] == 1 && error == nil,
         "test versions are left out unless asked for");
    PASS_EQUAL([[releases firstObject] tagName], @"v1", "the release is read");
    NSArray *assets = [CLMGitHubAPI extractISOAssetsFromReleases: releases
                                              includePrereleases: NO];
    PASS([assets count] == 1
         && [[[assets firstObject] objectForKey: @"size"] longLongValue] == 42,
         "its image is offered with its size");
    releases = [CLMGitHubAPI releasesFromResponseData: JSON(list)
                                           statusCode: 200
                                   includePrereleases: YES
                                                error: NULL];
    PASS([releases count] == 2, "test versions are listed when asked for");
    releases = [CLMGitHubAPI releasesFromResponseData: JSON(@"[]")
                                           statusCode: 200
                                   includePrereleases: NO
                                                error: &error];
    PASS(releases != nil && [releases count] == 0 && error == nil,
         "an empty list is a list, not an error");
  END_SET("release list")

  START_SET("order")
    NSString *two = @"[{\"tag_name\":\"v\",\"html_url\":\"https://example.org\","
      "\"assets\":[{\"name\":\"old.iso\",\"updated_at\":\"2026-01-01T00:00:00Z\","
      "\"browser_download_url\":\"https://example.org/old.iso\"},"
      "{\"name\":\"new.iso\",\"updated_at\":\"2026-03-01T00:00:00Z\","
      "\"browser_download_url\":\"https://example.org/new.iso\"}]}]";
    NSArray *releases = [CLMGitHubAPI releasesFromResponseData: JSON(two)
                                                    statusCode: 200
                                            includePrereleases: NO
                                                         error: NULL];
    NSArray *assets = [CLMGitHubAPI extractISOAssetsFromReleases: releases
                                              includePrereleases: NO];
    PASS_EQUAL([assets valueForKey: @"name"],
               ([NSArray arrayWithObjects: @"new.iso", @"old.iso", nil]),
               "the newest image comes first");
  END_SET("order")

  START_SET("refused and broken answers")
    NSString *limit = @"{\"message\":\"API rate limit exceeded\"}";
    NSError *error = nil;
    NSArray *releases = [CLMGitHubAPI releasesFromResponseData: JSON(limit)
                                                    statusCode: 403
                                            includePrereleases: NO
                                                         error: &error];
    PASS(releases == nil && [error code] == CLMGitHubAPIErrorBusy,
         "a refused request says the server is busy");
    PASS([[error localizedDescription] length] > 0, "with a message to show");
    error = nil;
    releases = [CLMGitHubAPI releasesFromResponseData: JSON(limit)
                                           statusCode: 429
                                   includePrereleases: NO
                                                error: &error];
    PASS(releases == nil && [error code] == CLMGitHubAPIErrorBusy,
         "too many requests is the same");
    error = nil;
    releases = [CLMGitHubAPI releasesFromResponseData: JSON(@"<html>")
                                           statusCode: 200
                                   includePrereleases: NO
                                                error: &error];
    PASS(releases == nil && [error code] == CLMGitHubAPIErrorUnexpected,
         "an answer that is no list is an error, not an empty list");
    error = nil;
    releases = [CLMGitHubAPI releasesFromResponseData: JSON(@"{}")
                                           statusCode: 500
                                   includePrereleases: NO
                                                error: &error];
    PASS(releases == nil && [error code] == CLMGitHubAPIErrorUnexpected,
         "a server failure is an error");
    PASS_EQUAL([error domain], CLMGitHubAPIErrorDomain, "in the API's domain");
  END_SET("refused and broken answers")
  [arp release];
  return 0;
}
