/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLPodcastDownloads.m - downloaded episodes and their files, the
 * names of the files and of podcast pictures.  Works in a scratch
 * folder. */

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
    NSString *r = [folder stringByAppendingPathComponent: @"Water Talk/other.mp3"];
    [@"longer sound" writeToFile: r atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    [d setFile: r ofEpisode: @"e7"];
    PASS([d sizeOfEpisodes: [NSArray arrayWithObject: @"e6"]] == 5, "the space an episode's file takes");
    PASS(([d sizeOfEpisodes: [NSArray arrayWithObjects: @"e6", @"e7", @"e5", nil]] == 17),
         "of several, those not downloaded take none");
    PASS([d totalSize] == 17, "the space all downloads take");
    NSString *u = [folder stringByAppendingPathComponent: @"Water Talk/third.mp3"];
    [@"x" writeToFile: u atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    [d setFile: u ofEpisode: @"e8"];
    PASS(([d removeEpisodes: [NSArray arrayWithObjects: @"e7", @"e8", @"e5", nil] except: @"e7"] == 1),
         "the downloads of a show removed, but the one that plays");
    PASS(![fm fileExistsAtPath: u] && [d fileOfEpisode: @"e8"] == nil, "its file is gone and forgotten");
    PASS([d fileOfEpisode: @"e7"] != nil, "the one that plays stays");
    [d forgetEpisode: @"e7"];
    [fm removeItemAtPath: r error: NULL];

    SLPodcastDownloads *again = [[[SLPodcastDownloads alloc] initWithFile: list folder: folder] autorelease];
    PASS_EQUAL([again fileOfEpisode: @"e6"], p, "downloads are remembered");
    [fm removeItemAtPath: p error: NULL];
    PASS([again fileOfEpisode: @"e6"] == nil, "a file that is gone counts as not downloaded");
    [again forgetEpisode: @"e6"];
    PASS([[again files] count] == 0, "a download can be forgotten");
  END_SET("files")

  START_SET("the file of a podcast's picture")
    NSString *a = SLPodcastArtworkFileName(@"https://example.com/feed.xml");
    PASS_EQUAL(a, SLPodcastArtworkFileName(@"https://example.com/feed.xml"), "the same feed, the same file");
    PASS(![a isEqual: SLPodcastArtworkFileName(@"https://example.com/other.xml")], "another feed, another file");
    PASS([a rangeOfString: @"/"].location == NSNotFound && [a hasSuffix: @".image"], "a plain file name");
  END_SET("the file of a podcast's picture")

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
