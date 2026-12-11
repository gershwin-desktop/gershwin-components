/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLLibraryDatabase.m - the library database: a new one gets the
 * schema, a library from the library file goes in and reads back the
 * same, later changes write only what changed, and the library file
 * written from the database is what SLLibraryFormat writes for the
 * library itself.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLLibrary.h"
#import "SLLibraryDatabase.h"
#import "SLLibraryFormat.h"
#import "SLTrack.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"
#include <sqlite3.h>

static NSString *tempPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"sl-db-%d-%@", (int)getpid(), name]];
}

static void removeDatabase(NSString *path)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: path error: NULL];
  [fm removeItemAtPath: [path stringByAppendingString: @"-wal"] error: NULL];
  [fm removeItemAtPath: [path stringByAppendingString: @"-shm"] error: NULL];
}

static NSString *fixture(void)
{
  return [[[NSString stringWithUTF8String: __FILE__] stringByDeletingLastPathComponent]
    stringByAppendingPathComponent: @"Fixtures/sample-export.xml"];
}

static NSDate *fixedDate(void)
{
  return [NSDate dateWithTimeIntervalSince1970: 1700000000];
}

// The whole library as the library file would hold it
static NSDictionary *plistOf(SLLibrary *lib)
{
  return [SLLibraryFormat propertyListForLibrary: lib applicationVersion: @"1.0"
                                            date: fixedDate()];
}

static SLTrack *song(NSString *name, NSString *artist)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.artist = artist;
  t.genre = @"Rock";
  t.totalTime = 200000;
  [t setPath: [NSString stringWithFormat: @"/music/%@ - %@.mp3", artist, name]];
  return t;
}

// A library with every kind of thing the database keeps
static SLLibrary *richLibrary(void)
{
  NSError *error = nil;
  SLLibrary *lib = [SLLibraryFormat readLibraryAtPath: fixture() error: &error];
  lib.musicFolder = @"file:///music/";
  [lib.extraProperties setObject: @"top" forKey: @"Unknown Top"];
  SLTrack *full = song(@"Caf\u00e9 \u00e0 minuit", @"Les Ondes");
  full.size = 31234567890LL;
  full.dateAdded = [NSDate dateWithTimeIntervalSince1970: 1200000000];
  full.playDate = [NSDate dateWithTimeIntervalSince1970: 1300000000];
  full.playCount = 42;
  full.rating = 80;
  full.compilation = YES;
  full.lyrics = @"line one\nline two";
  full.loudness = -1234;
  full.fileDevice = 2049;
  full.fileInode = 1234567;
  full.fileSize = 4567890;
  full.fileModified = 700000000.5;
  full.extraProperties = [NSMutableDictionary dictionaryWithObject: @"kept"
                                                            forKey: @"Some Future Key"];
  full = [lib addTrack: full];
  SLTrack *a = [lib addTrack: song(@"A", @"X")];
  SLTrack *b = [lib addTrack: song(@"B", @"Y")];

  SLPlaylist *mix = [lib addPlaylistNamed: @"Mix" smartRules: nil];
  [lib addTracks: @[b, full, b] toPlaylist: mix atIndex: NSNotFound];
  SLSmartRules *rules = [[SLSmartRules new] autorelease];
  [rules.rules addObject: [SLSmartRule ruleWithField: SLRuleFieldGenre op: SLRuleOpIs value: @"Rock"]];
  rules.liveUpdating = YES;
  [lib addPlaylistNamed: @"Rock" smartRules: rules];
  SLSmartRules *once = [[rules copy] autorelease];
  once.liveUpdating = NO;
  [lib addPlaylistNamed: @"Rock Then" smartRules: once];
  SLPlaylist *folder = [lib addFolderNamed: @"Folder"];
  SLPlaylist *inner = [lib addPlaylistNamed: @"Inner" smartRules: nil];
  [lib addTracks: @[a] toPlaylist: inner atIndex: NSNotFound];
  [lib movePlaylist: inner intoFolder: folder];
  [lib.preservedPlaylists addObject: @{@"Name": @"Movies", @"Movies": @YES,
                                       @"Playlist Items": @[]}];
  return lib;
}

static SLLibrary *reread(NSString *path)
{
  SLLibraryDatabase *db = [SLLibraryDatabase databaseAtPath: path error: NULL];
  SLLibrary *lib = [db readLibrary: NULL];
  [db close];
  return lib;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("schema")
    NSString *path = tempPath(@"schema.sqlite");
    removeDatabase(path);
    NSError *error = nil;
    SLLibraryDatabase *db = [SLLibraryDatabase databaseAtPath: path error: &error];
    PASS(db != nil && error == nil, "a new database opens");
    PASS([[db tableNames] isEqual: (@[@"library", @"playlist_items", @"playlists", @"tracks"])],
         "with tables for the library, its songs, playlists and their songs");
    PASS([db userVersion] == SLLibraryDatabaseVersion, "and the schema's version");
    PASS(![db hasLibrary], "it holds no library yet");
    SLLibraryChangeTracker *tracker = [[SLLibraryChangeTracker new] autorelease];
    SLLibrary *empty = [[SLLibrary new] autorelease];
    PASS([db writeChanges: [tracker takeChangesOfLibrary: empty] error: &error] && [db hasLibrary],
         "an empty library written makes it hold one");
    PASS([fm fileExistsAtPath: [path stringByAppendingString: @"-wal"]],
         "writes go to the write-ahead log");
    [db close];
    db = [SLLibraryDatabase databaseAtPath: path error: &error];
    PASS(db != nil && [db hasLibrary], "a database opens again as it was");
    [db close];
    removeDatabase(path);

    [@"this is not a database, only some text that is long enough to be read"
      writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    error = nil;
    PASS([SLLibraryDatabase databaseAtPath: path error: &error] == nil && error != nil,
         "a file that is not a database is refused, with the reason");
    removeDatabase(path);

    // What a later version of the program would leave
    sqlite3 *raw = NULL;
    sqlite3_open([path fileSystemRepresentation], &raw);
    sqlite3_exec(raw, "PRAGMA user_version = 99", NULL, NULL, NULL);
    sqlite3_close(raw);
    error = nil;
    PASS([SLLibraryDatabase databaseAtPath: path error: &error] == nil && error != nil,
         "a database of a newer schema is left alone");
    removeDatabase(path);
  END_SET("schema")

  START_SET("the library file goes into the database")
    NSString *path = tempPath(@"migrate.sqlite");
    removeDatabase(path);
    SLLibrary *lib = richLibrary();
    PASS([lib count] > 3, "the library file and the added songs are read");
    SLLibraryDatabase *db = [SLLibraryDatabase databaseAtPath: path error: NULL];
    SLLibraryChangeTracker *tracker = [[SLLibraryChangeTracker new] autorelease];
    SLLibraryChanges *changes = [tracker takeChangesOfLibrary: lib];
    PASS(changes.rewritesEverything && [changes.insertedTracks count] == [lib count]
         && [changes.playlists count] == [[lib playlists] count],
         "the first changes of a new database are everything");
    NSError *error = nil;
    PASS([db writeChanges: changes error: &error], "and are written");
    PASS([db countOfTable: @"tracks"] == (long long)[lib count], "a row for each song");
    [db close];

    SLLibrary *back = reread(path);
    PASS(back != nil && [back count] == [lib count], "the library reads back");
    PASS([plistOf(back) isEqual: plistOf(lib)],
         "with everything the library file holds the same");
    SLTrack *full = [back trackWithLocation: [[NSURL fileURLWithPath:
      @"/music/Les Ondes - Caf\u00e9 \u00e0 minuit.mp3"] absoluteString]];
    PASS(full.fileDevice == 2049 && full.fileInode == 1234567 && full.fileSize == 4567890
         && full.fileModified == 700000000.5,
         "and the identity of a song's file, which the library file does not hold");
    PASS([[full.extraProperties objectForKey: @"Some Future Key"] isEqual: @"kept"],
         "keys of other programs survive");
    SLPlaylist *live = nil;
    SLPlaylist *inner = nil;
    NSEnumerator *e = [[back playlists] objectEnumerator];
    SLPlaylist *p;
    while ((p = [e nextObject]) != nil)
      {
        if ([p.name isEqual: @"Rock"])
          {
            live = p;
          }
        if ([p.name isEqual: @"Inner"])
          {
            inner = p;
          }
      }
    PASS([[back tracksOfPlaylist: live] count] == 3,
         "a live smart playlist is worked out when read");
    PASS([[[back parentOfPlaylist: inner] name] isEqual: @"Folder"], "folders keep their playlists");
    removeDatabase(path);
  END_SET("the library file goes into the database")

  START_SET("changes")
    NSString *path = tempPath(@"changes.sqlite");
    removeDatabase(path);
    SLLibraryDatabase *db = [SLLibraryDatabase databaseAtPath: path error: NULL];
    [db writeChanges: [[[SLLibraryChangeTracker new] autorelease]
                        takeChangesOfLibrary: richLibrary()] error: NULL];
    SLLibrary *lib = [db readLibrary: NULL];
    SLLibraryChangeTracker *tracker = [[[SLLibraryChangeTracker alloc]
      initWithStoredLibrary: lib database: db] autorelease];
    PASS([[tracker takeChangesOfLibrary: lib] isEmpty], "a library just read has no changes");

    SLTrack *song1 = [[lib tracks] objectAtIndex: 0];
    [lib noteTrackPlayed: song1 at: [NSDate date]];
    SLLibraryChanges *changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.updatedTracks count] == 1 && [changes.insertedTracks count] == 0
         && [changes.deletedTrackRows count] == 0 && [changes.playlists count] == 0
         && [changes.libraryValues count] == 0,
         "a play changes one song, nothing else");
    PASS([db writeChanges: changes error: NULL] && [db lastWriteRowCount] == 1,
         "and is written as one row");
    PASS([[tracker takeChangesOfLibrary: lib] isEmpty], "written changes are not taken again");

    SLTrack *added = [lib addTrack: song(@"New", @"Z")];
    changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.insertedTracks count] == 1 && [changes.updatedTracks count] == 0,
         "a new song is inserted");
    [db writeChanges: changes error: NULL];

    SLPlaylist *mix = nil;
    NSEnumerator *e = [[lib playlists] objectEnumerator];
    SLPlaylist *p;
    while ((p = [e nextObject]) != nil)
      {
        if ([p.name isEqual: @"Mix"])
          {
            mix = p;
          }
      }
    [lib addTracks: @[added] toPlaylist: mix atIndex: 0];
    changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.playlists count] == 1 && [[changes.playlists objectAtIndex: 0] objectForKey: @"items"]
         && [changes.updatedTracks count] == 0,
         "adding to a playlist writes that playlist's songs");
    [db writeChanges: changes error: NULL];

    [lib renamePlaylist: mix to: @"Mixed"];
    changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.playlists count] == 1
         && [[changes.playlists objectAtIndex: 0] objectForKey: @"items"] == nil,
         "renaming one writes the playlist, not its songs");
    [db writeChanges: changes error: NULL];

    id removed = [lib removeTracksRemembering: @[added]];
    changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.deletedTrackRows count] == 1 && [changes.playlists count] == 1,
         "removing a song deletes its row and changes the playlist it was in");
    [db writeChanges: changes error: NULL];
    [lib restoreRemovedTracks: removed];
    changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.insertedTracks count] == 1, "undoing that puts the song back as a new row");
    [db writeChanges: changes error: NULL];

    [lib removePlaylist: mix];
    lib.musicFolder = @"file:///elsewhere/";
    changes = [tracker takeChangesOfLibrary: lib];
    PASS([changes.deletedPlaylistRows count] == 1 && [changes.libraryValues count] == 1,
         "a removed playlist and a library value are written too");
    [db writeChanges: changes error: NULL];
    [lib insertPlaylist: mix atIndex: 0];
    [db writeChanges: [tracker takeChangesOfLibrary: lib] error: NULL];

    SLLibrary *back = reread(path);
    PASS([plistOf(back) isEqual: plistOf(lib)],
         "after all that, the database holds the library as it is");
    PASS([[[back playlists] objectAtIndex: 0] storeRow] > 0
         && [[[[back playlists] objectAtIndex: 0] name] isEqual: @"Mixed"],
         "with the playlists in their order");

    song1.rating = 100;
    changes = [tracker takeChangesOfLibrary: lib];
    [tracker forgetStoredState];
    SLLibraryChanges *again = [tracker takeChangesOfLibrary: lib];
    PASS(again.rewritesEverything && [again.insertedTracks count] == [lib count],
         "after a failed write, everything is written anew");
    PASS([db writeChanges: again error: NULL] && [plistOf(reread(path)) isEqual: plistOf(lib)],
         "and nothing is lost");
    [db close];
    removeDatabase(path);
  END_SET("changes")

  START_SET("the library file written from the database")
    NSString *path = tempPath(@"mirror.sqlite");
    NSString *xml = tempPath(@"mirror.xml");
    removeDatabase(path);
    SLLibrary *lib = richLibrary();
    SLLibraryDatabase *db = [SLLibraryDatabase databaseAtPath: path error: NULL];
    [db writeChanges: [[[SLLibraryChangeTracker new] autorelease] takeChangesOfLibrary: lib]
               error: NULL];
    SLLibrary *mirror = [db readLibrary: NULL];
    PASS([SLLibraryFormat writeLibrary: mirror toPath: xml backupPath: nil
                    applicationVersion: @"1.0" error: NULL],
         "the library file is written from the database");
    SLLibrary *fromFile = [SLLibraryFormat readLibraryAtPath: xml error: NULL];
    PASS([plistOf(fromFile) isEqual: plistOf(lib)],
         "and reads back as the library itself would have been written");
    NSData *a = [SLLibraryFormat dataForLibrary: mirror applicationVersion: @"1.0"];
    NSData *b = [SLLibraryFormat dataForLibrary: lib applicationVersion: @"1.0"];
    PASS([a length] == [b length], "the file is the same size as one written from the library");
    [db close];
    removeDatabase(path);
    [fm removeItemAtPath: xml error: NULL];
  END_SET("the library file written from the database")

  [arp release];
  return 0;
}
