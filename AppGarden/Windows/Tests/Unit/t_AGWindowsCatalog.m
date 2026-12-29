/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Windows programs of Bottler's list among AppGarden's applications;
   headless, no network. The list is made here, in the form Bottler reads. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AGWindowsCatalog.h"
#import "AGWindowsApp.h"
#import "AGAuthor.h"
#import "AGCatalog.h"
#import "AGDownloadResolver.h"
#import "AGSearchIndex.h"
#include <sqlite3.h>

static NSString *const kHash = @"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

static BOOL makeList(NSString *path, NSArray *programs)
{
  NSMutableString *sql = [NSMutableString stringWithString:
      @"CREATE TABLE metadata(name TEXT, value TEXT);"
      @"INSERT INTO metadata VALUES('majorVersion','2');"
      @"CREATE TABLE packages(rowid INTEGER PRIMARY KEY, id TEXT, name TEXT, moniker TEXT,"
      @" latest_version TEXT, hash BLOB);"
      @"CREATE TABLE tags2(rowid INTEGER PRIMARY KEY, tag TEXT);"
      @"CREATE TABLE tags2_map(tag INT64, package INT64);"];
  NSUInteger row = 0;
  NSUInteger tagRow = 0;
  for (NSArray *program in programs)
    {
      row++;
      [sql appendFormat: @"INSERT INTO packages VALUES(%lu,'%@','%@','%@','1.0',X'%@');",
           (unsigned long)row, [program objectAtIndex: 0], [program objectAtIndex: 1],
           [program objectAtIndex: 2], kHash];
      for (NSString *tag in [program subarrayWithRange: NSMakeRange(3, [program count] - 3)])
        {
          tagRow++;
          [sql appendFormat: @"INSERT INTO tags2 VALUES(%lu,'%@');"
                             @"INSERT INTO tags2_map VALUES(%lu,%lu);",
               (unsigned long)tagRow, tag, (unsigned long)tagRow, (unsigned long)row];
        }
    }
  sqlite3 *database = NULL;
  BOOL ok = sqlite3_open([path fileSystemRepresentation], &database) == SQLITE_OK
      && sqlite3_exec(database, [sql UTF8String], NULL, NULL, NULL) == SQLITE_OK;
  sqlite3_close(database);
  return ok;
}

static AGApp *feedApp(NSString *name, NSString *repository)
{
  return [[[AGApp alloc] initWithFeedItem:
      @{ @"name": name, @"categories": @[ @"Utility" ],
         @"links": @[ @{ @"type": @"GitHub", @"url": repository } ] }] autorelease];
}

static void makeApplication(NSString *folder, NSString *name, NSDictionary *info)
{
  NSString *resources = [[folder stringByAppendingPathComponent: name]
      stringByAppendingPathComponent: @"Resources"];
  [[NSFileManager defaultManager] createDirectoryAtPath: resources withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  [info writeToFile: [resources stringByAppendingPathComponent: @"Info.plist"] atomically: YES];
}

int main(void)
{
  @autoreleasepool {
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *cache = [dir stringByAppendingPathComponent: @"Cache"];
  NSString *applications = [dir stringByAppendingPathComponent: @"Applications"];
  NSString *bottler = [dir stringByAppendingPathComponent: @"Bottler.app"];
  [fm createDirectoryAtPath: cache withIntermediateDirectories: YES attributes: nil error: NULL];
  makeApplication(dir, @"Bottler.app", @{ @"NSExecutable": @"Bottler" });
  NSString *testedPath = [bottler stringByAppendingPathComponent: @"Resources/TestedPrograms.plist"];
  [@{ @"Broken.Pad": @{ @"Fails": @"YES", @"Reason": @"Stops.", @"ProgramVersion": @"1.0",
                        @"WineVersion": @"11.0", @"Date": @"2026-12-23" },
     @"Acme.Ledger": @{ @"Works": @"YES", @"ProgramVersion": @"1.0",
                        @"WineVersion": @"11.0", @"Date": @"2026-12-23" },
     @"Other.Ledger": @{ @"Works": @"YES", @"ProgramVersion": @"1.0",
                         @"WineVersion": @"11.0", @"Date": @"2026-12-23" } }
      writeToFile: testedPath atomically: YES];
  AGCatalog *feed = [[[AGCatalog alloc]
      initWithApps: @[ feedApp(@"Zebra_Studio", @"zebra-studio/zebra"), feedApp(@"Draw", @"Some/Draw") ]
         fetchDate: [NSDate dateWithTimeIntervalSince1970: 1]] autorelease];
  AGWindowsCatalog *windows = [[[AGWindowsCatalog alloc] initWithBottlerPath: bottler
      cacheDirectory: cache applicationsFolder: applications] autorelease];
  PASS([[AGWindowsCatalog alloc] initWithBottlerPath: nil cacheDirectory: cache
                                  applicationsFolder: applications] == nil,
       "without Bottler there are no Windows programs");

  START_SET("the list")
    NSError *error = nil;
    PASS(![windows isStored] && [windows isOld], "at first there is no list");
    PASS([windows catalogByAddingProgramsToCatalog: feed error: &error] == nil && error != nil,
         "which is an error and no empty list");

    PASS(makeList([cache stringByAppendingPathComponent: @"index.db"], @[
      @[ @"Acme.Ledger", @"Ledger", @"ldg", @"accounting" ],
      @[ @"Acme.Aardvark", @"Aardvark", @"", @"foss", @"zoo" ],
      @[ @"Other.Ledger", @"Ledger", @"", @"open-source" ],
      @[ @"Broken.Pad", @"Pad", @"" ],
      @[ @"Acme.Runtime", @"Acme Runtime", @"", @"runtime" ],
      @[ @"some.draw", @"Draw for Windows", @"" ],
      @[ @"ZebraStudio.Zebra.Beta", @"Zebra Studio", @"" ],
      @[ @"Else.Draw", @"Draw", @"" ],
      @[ @"Acme.Books", @"Books", @"" ],
      @[ @"Hidden.Origin", @"Origin", @"" ] ]), "a list is made");
    [@"{\"icons_and_screenshots\": {\"ledger\": {\"icon\": \"https://icons.example.org/two.png\"},"
      @" \"aardvark\": {\"icon\": \"https://icons.example.org/zoo.png\"},"
      @" \"books\": {\"icon\": \"https://icons.example.org/books.png\"}}}"
        writeToFile: [cache stringByAppendingPathComponent: @"UniGetUI-Icons.json"]
         atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@{ @"Language": @"en", @"Programs": @{
          @"Hidden.Origin": @{ @"Description": @"Draws.", @"License": @"MIT",
                               @"Details": @{}, @"Repositories": @[ @"some/draw" ], @"VersionListSHA256": kHash,
                               @"IconURL": @"", @"IconSHA256": @"" },
          @"Acme.Books": @{ @"Description": @"Prints.", @"License": @"Proprietary", @"IconURL": @"",
                            @"Details": @{}, @"Repositories": @[], @"VersionListSHA256": kHash, @"IconSHA256": @"" },
          @"Acme.Ledger": @{ @"Description": @"Keeps the books.", @"License": @"Proprietary",
                             @"Details": @{}, @"Repositories": @[], @"VersionListSHA256": kHash,
                             @"IconURL": @"https://icons.example.org/ledger.ico", @"IconSHA256": kHash } } }
        writeToFile: [cache stringByAppendingPathComponent: @"Descriptions.plist"] atomically: YES];
    PASS([windows isStored] && ![windows isOld], "a new list is not fetched again");
    [fm setAttributes: @{ NSFileModificationDate: [NSDate dateWithTimeIntervalSinceNow: -7 * 3600] }
         ofItemAtPath: [cache stringByAppendingPathComponent: @"index.db"] error: NULL];
    PASS([windows isOld], "one of this morning is");

    [fm setAttributes: @{ NSFileModificationDate: [NSDate date] }
         ofItemAtPath: [cache stringByAppendingPathComponent: @"index.db"] error: NULL];
    __block AGCatalog *all = nil;
    __block int calls = 0;
    [windows addAppsToCatalog: feed isReload: NO completion: ^(AGCatalog *catalog) {
      all = [[catalog retain] autorelease];
      calls++;
    }];
    PASS(calls == 1, "the stored list is enough");
    PASS_EQUAL([[all apps] valueForKey: @"displayName"],
               (@[ @"Draw", @"Zebra Studio", @"Ledger (Acme)", @"Books", @"Draw", @"Aardvark", @"Ledger (Other)" ]),
               "Windows programs follow all others: tested ones first, those tagged as open source last");
    PASS([[all categories] containsObject: AGWindowsCategory]
         && [[all appsInCategory: AGWindowsCategory] count] == 5, "they have a category");
    PASS_EQUAL([[all appsToDiscover] valueForKey: @"displayName"], (@[ @"Draw", @"Zebra Studio" ]),
               "and are not among the applications to discover");
    PASS([all appNamed: @"windows:Broken.Pad"] == nil, "one that failed the test is not shown");
    PASS([all appNamed: @"windows:Acme.Runtime"] == nil, "nor is a runtime");
    PASS([all appNamed: @"windows:some.draw"] == nil, "nor what AppGarden has from the same repository");
    PASS([all appNamed: @"windows:ZebraStudio.Zebra.Beta"] == nil,
         "nor a program of the same name and maker");
    PASS([all appNamed: @"windows:Else.Draw"] != nil, "but one of another maker is");
    PASS([all appNamed: @"windows:Hidden.Origin"] == nil,
         "a repository in the fetched description counts too");
    PASS_EQUAL([all fetchDate], [feed fetchDate], "the feed's date stays");

    AGApp *ledger = [all appNamed: @"windows:Acme.Ledger"];
    PASS_EQUAL([ledger descriptionText], @"Keeps the books.", "a fetched description is shown");
    PASS_EQUAL([ledger license], @"Proprietary", "with the license");
    PASS_EQUAL([[[ledger authors] firstObject] name], @"Acme", "the maker is known");
    AGApp *other = [all appNamed: @"windows:Other.Ledger"];
    PASS([other descriptionText] == nil && [[other summary] hasPrefix: @"Other"],
         "maker and tags stand in for a missing one");

    PASS_EQUAL([[ledger iconURL] absoluteString], @"https://icons.example.org/ledger.ico",
               "the icon of the manifest is shown");
    PASS_EQUAL([[[all appNamed: @"windows:Acme.Books"] iconURL] absoluteString],
               @"https://icons.example.org/books.png", "or else one from the list of icons");
    PASS([[all appNamed: @"windows:Acme.Aardvark"] iconURL] == nil,
         "but none before the manifest told whether it has one");
    PASS([ledger pictureInIconData: [NSData dataWithBytes: "x" length: 1]] == nil,
         "a file that is no icon is not shown");

    AGSearchIndex *index = [[[AGSearchIndex alloc] initWithCatalog: all] autorelease];
    PASS([[index appsMatchingQuery: @"draw" inCategory: nil] count] == 2, "a search finds both kinds");
    PASS([[index appsMatchingQuery: @"draw" inCategory: AGWindowsCategory] count] == 1,
         "in its category only Windows programs");
    PASS([[[index appsMatchingQuery: @"draw" inCategory: nil] firstObject] sourceMark] == nil,
         "and first of all what is not for Windows");
    PASS_EQUAL([[index appsMatchingQuery: @"accounting" inCategory: nil] firstObject], ledger,
               "tags are searched");
    PASS_EQUAL([[index appsMatchingQuery: @"ldg" inCategory: nil] firstObject], ledger, "and short names");

    [fm removeItemAtPath: testedPath error: NULL];
    error = nil;
    PASS([windows catalogByAddingProgramsToCatalog: feed error: &error] == nil && error != nil,
         "without the results of the tests no program is shown");
  END_SET("the list")

  START_SET("installing")
    AGWindowsApp *app = [[[AGWindowsApp alloc] initWithIdentifier: @"Acme.Ledger" displayName: @"Ledger"
        maker: @"Acme" summary: @"Acme" keywords: @[] taggedOpenSource: NO tested: NO] autorelease];
    PASS([AGDownloadResolver kindForApp: app architecture: @"x86_64" payload: NULL]
         == AGDownloadKindOtherApplication, "nothing is downloaded by AppGarden");
    PASS_EQUAL([app installingApplication], @"Bottler", "Bottler installs it");
    PASS_EQUAL([app installingArguments],
               (@[ @"-catalogBottleName", @"Acme.Ledger", @"-autoInstallLaunch" ]),
               "asked for it and to start it");
    PASS([[AGWindowsApp alloc] initWithIdentifier: @"A.B" displayName: @"" maker: @"A" summary: nil
        keywords: @[] taggedOpenSource: NO tested: NO] == nil, "a program without a name is none");
    PASS_EQUAL([app sourceMark], @"Windows", "it is marked");
    PASS([fm fileExistsAtPath: [[@"../../Resources" stringByAppendingPathComponent: [app sourceMarkIconName]]
        stringByAppendingPathExtension: @"tiff"]], "with a picture there is");

    PASS([windows installedPathForApp: app] == nil,
         "without a folder for applications nothing is installed");
    makeApplication(applications, @"Editor.app", @{ @"NSExecutable": @"Editor" });
    makeApplication(applications, @"Damaged.app", @{ @"BottlerCatalogIdentifier": @[ @"Acme.Ledger" ] });
    PASS([windows installedPathForApp: app] == nil,
         "an application of another origin is none");
    makeApplication(dir, @"New.app", @{ @"BottlerCatalogIdentifier": @"acme.ledger" });
    NSString *path = [applications stringByAppendingPathComponent: @"Ledger 7.app"];
    [fm moveItemAtPath: [dir stringByAppendingPathComponent: @"New.app"] toPath: path error: NULL];
    PASS_EQUAL([windows installedPathForApp: app], path,
               "what Bottler made is found by its origin, whatever its name");
    [fm removeItemAtPath: path error: NULL];
    PASS([windows installedPathForApp: app] == nil, "until it is removed");

    [[NSFileManager defaultManager] setAttributes: @{ NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970: 5] }
                                     ofItemAtPath: applications error: NULL];
    AGApp *zebra = feedApp(@"Zebra", @"a/zebra");
    AGCatalog *shown = [[[AGCatalog alloc] initWithApps: @[ zebra, app ] fetchDate: nil] autorelease];
    PASS([[windows installedAppsInCatalog: shown] count] == 0, "nothing of Bottler's is there yet");
    makeApplication(applications, @"Ledger.app",
        @{ @"BottlerCatalogIdentifier": @"acme.ledger", @"BottlerProgram": @"C:\\l.exe" });
    makeApplication(applications, @"Gone.app",
        @{ @"BottlerCatalogIdentifier": @"Acme.Gone", @"BottlerProgram": @"C:\\g.exe" });
    makeApplication(applications, @"Tool 2.app",
        @{ @"BottlerProgram": @"C:\\t.exe", @"ApplicationName": @"Tool", @"NSIcon": @"Tool 2.png",
           @"NSApplicationVersion": @"2.5" });
    [[NSFileManager defaultManager] setAttributes: @{ NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970: 9] }
                                     ofItemAtPath: applications error: NULL];
    NSArray *there = [windows installedAppsInCatalog: shown];
    PASS_EQUAL([there valueForKey: @"displayName"], (@[ @"Gone", @"Ledger", @"Tool" ]),
               "everything Bottler made is listed, from the list, no longer in it or from a file");
    PASS([there objectAtIndex: 1] == app, "with what the catalog knows about it");
    AGWindowsApp *tool = [there lastObject];
    PASS_EQUAL([windows installedPathForApp: tool], [applications stringByAppendingPathComponent: @"Tool 2.app"],
               "one from a file can be opened");
    PASS([[tool iconURL] isFileURL] && [[[tool iconURL] path] hasSuffix: @"Tool 2.app/Resources/Tool 2.png"],
         "and has its own icon");
    PASS_EQUAL([tool furtherInformation], (@[ @[ @"Version", @"2.5" ] ]), "and its version");
    PASS([[windows installedAppsInCatalog: nil] count] == 3, "also without any list");
    [fm removeItemAtPath: [applications stringByAppendingPathComponent: @"Tool 2.app"] error: NULL];
    PASS([windows installedPathForApp: tool] == nil, "until it is removed as well");
  END_SET("installing")

  START_SET("details")
    AGWindowsApp *app = [[[AGWindowsApp alloc] initWithIdentifier: @"Acme.Ledger" displayName: @"Ledger"
        maker: @"Acme" summary: @"Acme" keywords: @[] taggedOpenSource: NO tested: NO] autorelease];
    PASS([[app furtherInformation] count] == 0, "nothing is said before it is known");
    [app takeDescription: @"Keeps books." license: @"Proprietary" details: @{
        @"PackageVersion": @"7.1", @"ReleaseDate": @"2026-12-23", @"Publisher": @"Acme Inc.",
        @"PublisherUrl": @"https://acme.example/", @"Description": @"Keeps books.\n\nAll of them.",
        @"PackageUrl": @"https://www.acme.example/ledger", @"PrivacyUrl": @"file:///etc/passwd" }];
    PASS_EQUAL([app summary], @"Keeps books.", "the card has the short description");
    PASS_EQUAL([app descriptionText], @"Keeps books.\n\nAll of them.", "the page the long one");
    PASS_EQUAL([[[app authors] firstObject] name], @"Acme Inc.", "the maker gets the full name");
    PASS_EQUAL([[[[app authors] firstObject] url] host], @"acme.example", "with an address");
    NSArray *rows = [app furtherInformation];
    NSMutableArray *names = [NSMutableArray array];
    for (NSArray *row in rows)
      {
        [names addObject: [row firstObject]];
      }
    PASS_EQUAL(names, (@[ @"Version", @"Released", @"Website" ]),
               "what is known has a row, and an address that is none of the web has not");
    PASS([[[rows objectAtIndex: 1] objectAtIndex: 1] rangeOfString: @"2026"].length > 0, "the date is written out");
    PASS_EQUAL([[rows lastObject] objectAtIndex: 1], @"www.acme.example", "a link shows where it leads");
    [app setDownloadSize: 34600000];
    PASS_EQUAL([[app furtherInformation] objectAtIndex: 2], (@[ @"Download size", @"35 MB" ]), "the size in MB");
    [app setDownloadSize: 2000];
    PASS_EQUAL([[[app furtherInformation] objectAtIndex: 2] lastObject], @"1 MB", "never zero");
    [app setDownloadSize: 1250000000];
    PASS([[[[app furtherInformation] objectAtIndex: 2] lastObject] hasSuffix: @" GB"], "a large one in GB");
    [app setDownloadSize: -1];
    PASS_EQUAL([[[app furtherInformation] objectAtIndex: 2] lastObject], @"Unknown", "and one no server tells");
  END_SET("details")

  [fm removeItemAtPath: dir error: NULL];
  }
  return 0;
}
