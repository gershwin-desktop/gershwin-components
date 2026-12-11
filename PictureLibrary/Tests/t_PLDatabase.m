/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLDatabase.m - the library's SQLite store: the schema it makes, a
 * library written and read back, small changes written as small
 * transactions, reopening, bringing a first-version library up to date
 * and refusing one from a newer version.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLDatabase.h"
#import "PLLibrary.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLSmartRules.h"
#include <sqlite3.h>

static NSString *tempPath(NSString *name)
{
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PLDatabase-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  return [dir stringByAppendingPathComponent: name];
}

static PLPhoto *photo(NSString *name, NSTimeInterval taken)
{
  PLPhoto *p = [[PLPhoto new] autorelease];
  p.path = [@"Originals/2024/06/01" stringByAppendingPathComponent: name];
  p.originalName = name;
  p.dateTaken = [NSDate dateWithTimeIntervalSinceReferenceDate: taken];
  p.width = 4000;
  p.height = 3000;
  p.fileSize = 2000000;
  p.format = @"JPEG";
  return p;
}

static PLDatabase *openDB(NSString *path)
{
  NSError *error = nil;
  PLDatabase *db = [PLDatabase databaseAtPath: path error: &error];
  if (db == nil)
    {
      NSLog(@"open failed: %@", error);
    }
  return db;
}

static BOOL writeDB(PLDatabase *db, PLLibrary *lib)
{
  NSError *error = nil;
  BOOL ok = [db writeChanges: [lib takeChanges] error: &error];
  if (!ok)
    {
      NSLog(@"write failed: %@", error);
    }
  return ok;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("schema")
    NSString *path = tempPath(@"new.sqlite");
    PLDatabase *db = openDB(path);
    PASS(db != nil, "a new database is made");
    PASS([db userVersion] == PLDatabaseVersion, "with the current schema version");
    PASS_EQUAL([db journalMode], @"wal", "written through a write-ahead log");
    NSArray *tables = [db tableNames];
    PASS([tables containsObject: @"photos"] && [tables containsObject: @"events"]
         && [tables containsObject: @"albums"] && [tables containsObject: @"album_photos"]
         && [tables containsObject: @"keywords"] && [tables containsObject: @"photo_keywords"]
         && [tables containsObject: @"library"], "with tables for photos, events, albums and keywords");
    PLLibrary *lib = [db readLibrary: NULL];
    PASS(lib != nil && [[lib photos] count] == 0, "and an empty library in it");
    [db close];
  END_SET("schema")

  START_SET("writing and reading back")
    NSString *path = tempPath(@"library.sqlite");
    PLDatabase *db = openDB(path);
    PLLibrary *lib = [[PLLibrary new] autorelease];
    PLPhoto *a = photo(@"a.jpg", 1000);
    PLPhoto *b = photo(@"b.jpg", 2000);
    a.title = @"Harbor";
    a.photoDescription = @"Boats at dusk";
    a.cameraMake = @"Maker";
    a.cameraModel = @"Model 5";
    a.exposure = @"1/125 s, f/8";
    a.keywords = @[@"sea", @"boats"];
    NSArray *events = [lib importPhotos: @[a, b] date: [NSDate dateWithTimeIntervalSinceReferenceDate: 5000]
                                  split: PLEventSplitImport];
    PLAlbum *album = [lib addAlbumNamed: @"Best" kind: PLAlbumKindAlbum inFolder: 0];
    [lib addPhotos: @[b, a] toAlbum: album];
    PLAlbum *smart = [lib addAlbumNamed: @"Starred" kind: PLAlbumKindSmart inFolder: 0];
    PLSmartRules *rules = [[PLSmartRules new] autorelease];
    rules.rules = @[[PLSmartRule ruleWithField: PLRuleFieldRating op: PLRuleIsGreaterThan value: @"3"]];
    [lib setRules: rules ofAlbum: smart];
    [lib setEdits: [[PLEdits edits] editsByRotatingClockwise: YES] ofPhoto: b];
    PASS(writeDB(db, lib), "a new library is written");
    PASS([db countOfTable: @"photos"] == 2 && [db countOfTable: @"events"] == 1
         && [db countOfTable: @"albums"] == 2 && [db countOfTable: @"album_photos"] == 2
         && [db countOfTable: @"photo_keywords"] == 2, "every row is there");
    [db close];

    db = openDB(path);
    PASS(db != nil && [db userVersion] == PLDatabaseVersion, "it opens again");
    PLLibrary *read = [db readLibrary: NULL];
    PLPhoto *ra = [read photoWithID: a.photoID];
    PLPhoto *rb = [read photoWithID: b.photoID];
    PASS(ra != nil && rb != nil && [[read photos] count] == 2, "with both photos");
    PASS_EQUAL(ra.title, @"Harbor", "the title");
    PASS_EQUAL(ra.photoDescription, @"Boats at dusk", "the description");
    PASS_EQUAL(ra.keywords, (@[@"boats", @"sea"]), "the keywords");
    PASS_EQUAL([ra cameraName], @"Maker Model 5", "the camera");
    PASS([ra.dateTaken timeIntervalSinceReferenceDate] == 1000, "the date taken");
    PASS(ra.width == 4000 && ra.height == 3000 && ra.fileSize == 2000000, "the size");
    PASS(rb.edits.quarterTurns == 1 && rb.editRevision == 1, "the edits, original kept apart");
    PASS([read lastImportID] == 1, "the last import");
    PASS([[read events] count] == 1
         && [[[read events][0] name] isEqual: [(PLEvent *)events[0] name]], "the event");
    PLAlbum *ralbum = [read albumWithID: album.albumID];
    PASS_EQUAL([[read photosInAlbum: ralbum now: [NSDate date]] valueForKey: @"originalName"],
               (@[@"b.jpg", @"a.jpg"]), "the album, in its order");
    PLAlbum *rsmart = [read albumWithID: smart.albumID];
    PASS(rsmart.kind == PLAlbumKindSmart && [rsmart.rules.rules count] == 1
         && [(PLSmartRule *)rsmart.rules.rules[0] op] == PLRuleIsGreaterThan, "the smart album's rules");

    // A rating is one UPDATE
    [read setRating: 4 ofPhotos: @[ra]];
    PASS(writeDB(db, read), "a rating is written");
    PASS([db lastWriteStatementCount] == 1, "as one statement");
    PASS([[read photosInAlbum: rsmart now: [NSDate date]] count] == 1, "the smart album follows it");

    [read setKeywords: @[@"sea"] ofPhoto: ra];
    PASS(writeDB(db, read), "a keyword taken away is written");
    PASS([db countOfTable: @"photo_keywords"] == 1, "its link is gone");

    PASS([read takeChanges] == nil, "nothing changed, nothing to write");

    [read moveToTrash: @[rb]];
    PASS(writeDB(db, read), "the Trash is written");
    [read removePhotos: @[rb]];
    PASS(writeDB(db, read), "a photo deleted for good is written");
    PASS([db countOfTable: @"photos"] == 1 && [db countOfTable: @"album_photos"] == 1,
         "its row and its place in the album are gone");
    [db close];

    db = openDB(path);
    PLLibrary *again = [db readLibrary: NULL];
    PASS([[again photos] count] == 1 && [again photoWithID: a.photoID].rating == 4
         && [[again photoWithID: a.photoID].keywords isEqual: @[@"sea"]],
         "reopened, the library is as it was left");
    PLPhoto *c = photo(@"c.jpg", 3000);
    [again importPhotos: @[c] date: [NSDate date] split: PLEventSplitDay];
    PASS(c.photoID > a.photoID && [again lastImportID] == 2, "new photos and imports get new numbers");
    [db close];
  END_SET("writing and reading back")

  START_SET("failed writes are taken back")
    NSString *path = tempPath(@"failing.sqlite");
    PLDatabase *db = openDB(path);
    PLLibrary *lib = [[PLLibrary new] autorelease];
    PLPhoto *a = photo(@"a.jpg", 1000);
    [lib importPhotos: @[a] date: [NSDate date] split: PLEventSplitDay];
    PLLibraryChanges *changes = [lib takeChanges];
    [db close];
    PASS(![db writeChanges: changes error: NULL], "a closed database cannot be written");
    [lib takeBackChanges: changes];
    db = openDB(path);
    PASS(writeDB(db, lib) && [db countOfTable: @"photos"] == 1, "the changes go with the next write");
    [db close];
  END_SET("failed writes are taken back")

  START_SET("migration")
    NSString *path = tempPath(@"old.sqlite");
    sqlite3 *raw = NULL;
    sqlite3_open([path fileSystemRepresentation], &raw);
    NSString *sql = [[PLDatabase firstSchema] stringByAppendingString:
      @"INSERT INTO photos (photo_id, path, keywords, rating, event_id) VALUES (7, 'Originals/x.jpg', 'Beach, sun,beach', 3, 1);"
      @"INSERT INTO events (event_id, name) VALUES (1, 'Summer');"
      @"PRAGMA user_version = 1;"];
    PASS(sqlite3_exec(raw, [sql UTF8String], NULL, NULL, NULL) == SQLITE_OK, "a first-version library");
    sqlite3_close(raw);
    PLDatabase *db = openDB(path);
    PASS(db != nil && [db userVersion] == PLDatabaseVersion, "is brought up to date when opened");
    PASS([[db tableNames] containsObject: @"keywords"], "it gets the keyword tables");
    PLLibrary *lib = [db readLibrary: NULL];
    PLPhoto *p = [lib photoWithID: 7];
    PASS(p != nil && p.rating == 3, "its photos are kept");
    PASS_EQUAL(p.keywords, (@[@"Beach", @"sun"]), "their keywords are moved over, each once");
    PASS([db countOfTable: @"keywords"] == 2, "into the keyword table");
    [db close];
  END_SET("migration")

  START_SET("newer")
    NSString *path = tempPath(@"newer.sqlite");
    sqlite3 *raw = NULL;
    sqlite3_open([path fileSystemRepresentation], &raw);
    NSString *sql = [NSString stringWithFormat: @"PRAGMA user_version = %d;", PLDatabaseVersion + 1];
    sqlite3_exec(raw, [sql UTF8String], NULL, NULL, NULL);
    sqlite3_close(raw);
    NSError *error = nil;
    PASS([PLDatabase databaseAtPath: path error: &error] == nil && error != nil,
         "a library from a newer version is left alone");
  END_SET("newer")

  [[NSFileManager defaultManager] removeItemAtPath: [tempPath(@"x") stringByDeletingLastPathComponent] error: NULL];
  [arp release];
  return 0;
}
