/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The applications Build compiles from source, read from Build's catalog,
   and when AppGarden lists them; headless, no network. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AGBuildCatalog.h"
#import "AGApp.h"
#import "AGCatalog.h"
#import "AGDownloadResolver.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  START_SET("AGBuildCatalog");

  NSArray *entries = @[
    @{ @"Name": @"WhiteGate",
       @"GitURL": @"https://github.com/wainohito/whitegate-next",
       @"Description": @"See which programs connect where and how much they send",
       @"Category": @"Network",
       @"IconURL": @"https://raw.githubusercontent.com/wainohito/whitegate-next/main/WhiteGate/WhiteGate.png",
       @"MakeArgs": @[ @"X=1" ] },
    @{ @"Name": @"Clock & Ledger",
       @"GitURL": @"https://github.com/example/clock-ledger",
       @"IconURL": @"https://raw.githubusercontent.com/example/clock-ledger/main/Resources/Clock and Ledger.png",
       @"ScreenshotURL": @"http://example.org/plain-http.png" },
    @{ @"Name": @"NoGit" },
    @{ @"GitURL": @"https://github.com/example/nameless" },
    @"not a dictionary",
  ];
  NSArray *apps = [AGBuildCatalog appsFromEntries: entries];
  PASS([apps count] == 2, "entries without a name or repository are skipped");

  AGApp *white = [apps objectAtIndex: 0];
  PASS([white buildsFromSource], "an entry of Build's catalog is built from source");
  PASS_EQUAL([white name], @"build:WhiteGate", "its name never takes an AppImage's place");
  PASS_EQUAL([white displayName], @"WhiteGate", "it shows the entry's name");
  PASS_EQUAL([white buildCatalogName], @"WhiteGate", "Build is asked for the entry's name");
  PASS_EQUAL([white categories], (@[ @"Network" ]), "it is in the entry's category");
  PASS_EQUAL([[white iconURL] absoluteString],
             @"https://raw.githubusercontent.com/wainohito/whitegate-next/main/WhiteGate/WhiteGate.png",
             "it has the entry's icon");
  PASS_EQUAL([white githubRepo], @"wainohito/whitegate-next", "its repository is known");
  PASS([[white summary] length] > 0 && [[white descriptionText] hasPrefix: @"See which"],
       "the description is its text");
  PASS([white catalogPageURL] == nil && [white downloadPageURL] == nil,
       "there is no AppImage page for it");

  AGApp *ledger = [apps objectAtIndex: 1];
  PASS_EQUAL([ledger categories], (@[ @"Unknown" ]), "an entry without a category is in Unknown");
  PASS_EQUAL([[ledger iconURL] absoluteString],
             @"https://raw.githubusercontent.com/example/clock-ledger/main/Resources/Clock%20and%20Ledger.png",
             "an address with spaces is percent-encoded");
  PASS([ledger screenshotURL] == nil, "only https addresses are fetched");

  NSDictionary *feedItem = @{ @"name": @"WhiteGate", @"categories": @[ @"Network" ] };
  AGApp *appImage = [[[AGApp alloc] initWithFeedItem: feedItem] autorelease];
  AGCatalog *feed = [[[AGCatalog alloc] initWithApps: @[ appImage ]
                                           fetchDate: [NSDate dateWithTimeIntervalSince1970: 1]] autorelease];
  AGCatalog *merged = [AGBuildCatalog catalog: feed addingApps: apps];
  PASS([[merged apps] count] == 3, "the source applications join the feed's");
  PASS([merged appNamed: @"WhiteGate"] == appImage
       && [[merged appNamed: @"build:WhiteGate"] buildsFromSource],
       "an AppImage and a source build of the same name both stay");
  PASS([[merged categories] containsObject: @"Unknown"]
       && [[merged appsInCategory: @"Network"] count] == 2,
       "their categories join the sidebar's");
  PASS_EQUAL([merged fetchDate], [feed fetchDate], "the feed's date stays");
  PASS([AGBuildCatalog catalog: feed addingApps: @[]] == feed, "nothing to add leaves the catalog");
  PASS([AGBuildCatalog catalog: nil addingApps: apps] == nil, "no feed, nothing to add to");

  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_AGBuildCatalog-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject: dir forKey: @"AGSourcesPath"];
  PASS([AGBuildCatalog sourcesAvailable], "a sources folder turns the source applications on");
  [defaults setObject: [dir stringByAppendingPathComponent: @"missing"] forKey: @"AGSourcesPath"];
  PASS(![AGBuildCatalog sourcesAvailable], "without one they stay off");
  NSString *file = [dir stringByAppendingPathComponent: @"file"];
  [@"x" writeToFile: file atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  [defaults setObject: file forKey: @"AGSourcesPath"];
  PASS(![AGBuildCatalog sourcesAvailable], "a file of that name is not a sources folder");
  [defaults removeObjectForKey: @"AGSourcesPath"];
  PASS_EQUAL([AGBuildCatalog sourcesPath], @"/Developer/Library/Sources",
             "the sources folder is /Developer/Library/Sources");
  PASS([[AGBuildCatalog cachePath] hasSuffix:
           @"Library/Caches/io.github.gershwin-desktop.Build/Catalog.plist"],
       "the catalog is kept where Build keeps it");

  /* Where Build put an application, which is when it counts as installed. */
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *first = [dir stringByAppendingPathComponent: @"Applications"];
  NSString *second = [dir stringByAppendingPathComponent: @"Local"];
  [fm createDirectoryAtPath: [first stringByAppendingPathComponent: @"Games/Chess.app"]
withIntermediateDirectories: YES attributes: nil error: NULL];
  [fm createDirectoryAtPath: [second stringByAppendingPathComponent: @"WhiteGate.app"]
withIntermediateDirectories: YES attributes: nil error: NULL];
  [fm createDirectoryAtPath: [first stringByAppendingPathComponent: @"WhiteGate.app"]
withIntermediateDirectories: YES attributes: nil error: NULL];
  NSArray *roots = @[ [dir stringByAppendingPathComponent: @"missing"], first, second ];
  PASS_EQUAL([AGBuildCatalog installedAppPathForName: @"WhiteGate" inRoots: roots],
             [first stringByAppendingPathComponent: @"WhiteGate.app"],
             "the first folder holding the application wins");
  PASS_EQUAL([AGBuildCatalog installedAppPathForName: @"Chess" inRoots: roots],
             [first stringByAppendingPathComponent: @"Games/Chess.app"],
             "an application one folder down is found");
  PASS([AGBuildCatalog installedAppPathForName: @"Clock" inRoots: roots] == nil,
       "an application in none of the folders is not installed");
  PASS([AGBuildCatalog installedAppPathForName: @"../Local/WhiteGate" inRoots: roots] == nil,
       "a name with a slash never leaves the folders");
  PASS([[AGBuildCatalog applicationRoots] containsObject: @"/Local/Applications"],
       "Build's usual install folder is searched");
  [fm removeItemAtPath: dir error: NULL];

  /* Get starts Build, never a download of the repository's releases. */
  {
    id payload = nil;
    AGDownloadKind kind = [AGDownloadResolver kindForApp: white
                                            architecture: @"x86_64"
                                                 payload: &payload];
    PASS(kind == AGDownloadKindBuildFromSource, "a source application is built");
    PASS_EQUAL(payload, @"WhiteGate", "the payload is the name Build knows it by");
  }

  END_SET("AGBuildCatalog");
  [arp release];
  return 0;
}
