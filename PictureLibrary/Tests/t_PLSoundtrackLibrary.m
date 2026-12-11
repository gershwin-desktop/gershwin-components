/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLSoundtrackLibrary.m - the playlists and songs of a small database
 * shaped like SoundLibrary's, read without changing it, and libraries
 * that are missing, busy, damaged or newer giving no soundtrack.
 * Headless. */

#import <Foundation/Foundation.h>
#include <sqlite3.h>
#include <unistd.h>
#include <math.h>
#import "Testing.h"
#import "PLSoundtrackLibrary.h"

static BOOL run(sqlite3 *db, NSString *sql)
{
  char *message = NULL;
  int result = sqlite3_exec(db, [sql UTF8String], NULL, NULL, &message);
  if (result != SQLITE_OK)
    {
      fprintf(stderr, "SQL failed: %s\n", message ? message : "?");
      sqlite3_free(message);
    }
  return result == SQLITE_OK;
}

// The tables as SoundLibrary makes them, with the columns read here and
// a few of the others
static NSString *const kSchema =
  @"CREATE TABLE library (key TEXT PRIMARY KEY, value BLOB);"
  @"CREATE TABLE tracks (row INTEGER PRIMARY KEY, track_id INTEGER, persistent_id TEXT, name TEXT,"
  @" artist TEXT, album_artist TEXT, album TEXT, genre TEXT, total_time INTEGER, disc_number INTEGER,"
  @" track_number INTEGER, disabled INTEGER, sort_artist TEXT, sort_album_artist TEXT, sort_album TEXT,"
  @" podcast INTEGER, track_type TEXT, location TEXT, extra BLOB);"
  @"CREATE TABLE playlists (row INTEGER PRIMARY KEY, position INTEGER NOT NULL,"
  @" playlist_id INTEGER, persistent_id TEXT, name TEXT, folder INTEGER,"
  @" parent_persistent_id TEXT, smart_rules BLOB, foreign_smart INTEGER, extra BLOB);"
  @"CREATE TABLE playlist_items (playlist INTEGER NOT NULL, position INTEGER NOT NULL,"
  @" track_id INTEGER NOT NULL, PRIMARY KEY (playlist, position)) WITHOUT ROWID;";

static NSString *fileURL(NSString *path)
{
  return [[NSURL fileURLWithPath: path] absoluteString];
}

static BOOL makeLibrary(NSString *path, NSString *dir, int version, BOOL wal)
{
  sqlite3 *db = NULL;
  if (sqlite3_open([path fileSystemRepresentation], &db) != SQLITE_OK)
    {
      return NO;
    }
  NSString *a = fileURL([dir stringByAppendingPathComponent: @"a.mp3"]);
  NSString *b = fileURL([dir stringByAppendingPathComponent: @"b.mp3"]);
  NSString *c = fileURL([dir stringByAppendingPathComponent: @"c.ogg"]);
  NSString *gone = fileURL([dir stringByAppendingPathComponent: @"gone.mp3"]);
  NSString *rows = [NSString stringWithFormat:
    @"INSERT INTO tracks (row, track_id, name, artist, album_artist, album, total_time, disc_number,"
    @" track_number, disabled, podcast, location) VALUES"
    @" (1, 101, 'Second Song', 'Zed', NULL, 'Blue', 200000, 1, 2, 0, 0, '%@'),"
    @" (2, 102, 'First Song', 'Zed', '', 'Blue', 180500, 1, 1, 0, 0, '%@'),"
    @" (3, 103, 'Guest Song', 'Guest', 'Abba Tribute', 'Covers', 61000, 1, 1, 0, 0, '%@'),"
    @" (4, 104, 'Lost Song', 'Moe', NULL, 'Gone', 90000, 1, 1, NULL, NULL, '%@'),"
    @" (5, 105, 'A Show', 'Host', NULL, 'Talk', 3600000, 1, 1, 0, 1, '%@'),"
    @" (6, 106, 'A Station', 'Radio', NULL, '', 0, 0, 0, 0, 0, 'http://example.invalid/stream'),"
    @" (7, 107, 'Switched Off', 'Zed', NULL, 'Blue', 100000, 1, 3, 1, 0, '%@');"
    @"INSERT INTO playlists (row, position, playlist_id, persistent_id, name, folder) VALUES"
    @" (1, 0, 1, 'AAAA', 'Road Trip', 0),"
    @" (2, 1, 2, 'BBBB', 'Folder', 1),"
    @" (3, 2, 3, 'CCCC', 'Live Smart', 0),"
    @" (4, 3, 4, 'DDDD', 'Only Streams', 0),"
    @" (5, 4, 5, NULL, 'Quiet', 0);"
    @"INSERT INTO playlist_items VALUES (1, 0, 103), (1, 1, 101), (1, 2, 999), (1, 3, 104),"
    @" (2, 0, 101), (4, 0, 106), (5, 0, 102);"
    @"PRAGMA user_version = %d;", a, b, c, gone, a, a, version];
  BOOL ok = run(db, kSchema) && run(db, rows);
  if (wal)
    {
      ok = ok && run(db, @"PRAGMA journal_mode = WAL;");
    }
  sqlite3_close(db);
  return ok;
}

static NSArray *names(NSArray *songs)
{
  return [songs valueForKey: @"name"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PLSoundtrackLibrary-%d", (int)getpid()]];
  [fm removeItemAtPath: dir error: NULL];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  for (NSString *name in @[@"a.mp3", @"b.mp3", @"c.ogg"])
    {
      [[NSData dataWithBytes: "ID3" length: 3] writeToFile: [dir stringByAppendingPathComponent: name]
                                                atomically: NO];
    }
  NSString *path = [dir stringByAppendingPathComponent: @"SoundLibrary Library.sqlite"];

  START_SET("songs and playlists")
    PASS(makeLibrary(path, dir, 1, YES), "a library is made");
    NSData *before = [NSData dataWithContentsOfFile: path];
    NSError *error = nil;
    PLSoundtrackLibrary *library = [PLSoundtrackLibrary libraryAtPath: path error: &error];
    PASS(library != nil && error == nil, "it is read");
    PASS_EQUAL(names([library songs]), (@[@"Guest Song", @"Lost Song", @"First Song", @"Second Song"]),
               "songs that are files, by artist (the album's first), album and track");
    PLSoundtrackSong *guest = [[library songs] objectAtIndex: 0];
    PASS_EQUAL(guest.artist, @"Abba Tribute", "an album's artist goes before the song's");
    PASS(fabs(guest.seconds - 61) < 1e-9, "lengths come in seconds");
    PASS([guest.path hasSuffix: @"/c.ogg"], "and files as paths");
    PASS_EQUAL([[library playlists] valueForKey: @"name"], (@[@"Road Trip", @"Quiet"]),
               "playlists with songs, without folders, live smart playlists or streams");
    PLSoundtrackPlaylist *trip = [library playlistWithPersistentID: @"AAAA"];
    PASS_EQUAL(names(trip.songs), (@[@"Guest Song", @"Second Song", @"Lost Song"]),
               "a playlist's songs in its order, unknown ones left out");
    PASS([[library playlistWithPersistentID: @"row-5"].name isEqual: @"Quiet"],
         "a playlist without an ID is found by its row");
    PASS([library playlistWithPersistentID: @"BBBB"] == nil, "a folder is no playlist");
    PASS_EQUAL(names([library songsWithIDs: @[@102, @999, @103, @"x"]]), (@[@"First Song", @"Guest Song"]),
               "chosen songs come in the chosen order, the unknown left out");
    NSArray *playable = PLSoundtrackPlayableSongs(trip.songs);
    PASS_EQUAL(names(playable), (@[@"Guest Song", @"Second Song"]), "a song whose file is gone is skipped");
    PASS(fabs(PLSoundtrackLength(playable) - 261) < 1e-9, "and the rest last as long as their songs");
    PASS([before isEqual: [NSData dataWithContentsOfFile: path]], "the database is left as it was");
  END_SET("songs and playlists")

  START_SET("libraries without a soundtrack")
    NSError *error = nil;
    NSString *missing = [dir stringByAppendingPathComponent: @"none.sqlite"];
    PASS([PLSoundtrackLibrary libraryAtPath: missing error: &error] == nil && error != nil,
         "a missing library gives nothing");
    PASS(![fm fileExistsAtPath: missing], "and is not made");
    NSString *newer = [dir stringByAppendingPathComponent: @"newer.sqlite"];
    makeLibrary(newer, dir, 2, NO);
    error = nil;
    PASS([PLSoundtrackLibrary libraryAtPath: newer error: &error] == nil && error != nil,
         "a library of a newer layout is not read");
    NSString *empty = [dir stringByAppendingPathComponent: @"empty.sqlite"];
    makeLibrary(empty, dir, 0, NO);
    PASS([PLSoundtrackLibrary libraryAtPath: empty error: NULL] == nil, "nor one of no known layout");
    NSString *junk = [dir stringByAppendingPathComponent: @"junk.sqlite"];
    [@"not a database at all, just some text that is long enough" writeToFile: junk atomically: NO
                                                                    encoding: NSUTF8StringEncoding error: NULL];
    PASS([PLSoundtrackLibrary libraryAtPath: junk error: NULL] == nil, "a file that is no database gives nothing");
    PASS([PLSoundtrackLibrary libraryAtPath: nil error: NULL] == nil, "nor does no path");

    NSString *busy = [dir stringByAppendingPathComponent: @"busy.sqlite"];
    makeLibrary(busy, dir, 1, NO);
    sqlite3 *writer = NULL;
    sqlite3_open([busy fileSystemRepresentation], &writer);
    run(writer, @"BEGIN EXCLUSIVE; UPDATE tracks SET name = 'Busy' WHERE row = 1;");
    NSDate *start = [NSDate date];
    error = nil;
    PASS([PLSoundtrackLibrary libraryAtPath: busy error: &error] == nil && error != nil,
         "a library locked by its writer gives nothing");
    PASS(-[start timeIntervalSinceNow] < 5, "after a short wait");
    run(writer, @"ROLLBACK;");
    sqlite3_close(writer);
    PASS([PLSoundtrackLibrary libraryAtPath: busy error: NULL] != nil, "and is read once it is free");
  END_SET("libraries without a soundtrack")

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
