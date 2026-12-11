/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLLibraryFormat.m - the library file: a written library reads back
 * the same, the previous file is kept, another program's export imports
 * with its playlists and smart playlist, unknown keys survive, and broken
 * files are refused.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLLibrary.h"
#import "SLLibraryFormat.h"
#import "SLTrack.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"

static NSString *tempPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"sl-%d-%@", (int)getpid(), name]];
}

static SLTrack *fullTrack(void)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = @"Caf\u00e9 \u00e0 minuit";
  t.artist = @"Les Ondes";
  t.albumArtist = @"Various Artists";
  t.album = @"Nuits";
  t.genre = @"Chanson";
  t.composer = @"M. Ondes";
  t.comments = @"first <take> & best";
  t.kind = @"FLAC audio file";
  t.size = 31234567890LL;
  t.totalTime = 245123;
  t.discNumber = 2;
  t.discCount = 3;
  t.trackNumber = 7;
  t.trackCount = 12;
  t.year = 1999;
  t.bitRate = 912;
  t.sampleRate = 48000;
  t.dateModified = [NSDate dateWithTimeIntervalSince1970: 1100000000];
  t.dateAdded = [NSDate dateWithTimeIntervalSince1970: 1200000000];
  t.playCount = 42;
  t.playDate = [NSDate dateWithTimeIntervalSince1970: 1300000000];
  t.rating = 60;
  t.hasArtwork = YES;
  t.grouping = @"Side B";
  t.bpm = 96;
  t.skipCount = 3;
  t.skipDate = [NSDate dateWithTimeIntervalSince1970: 1310000000];
  t.compilation = YES;
  t.sortName = @"Cafe";
  t.sortArtist = @"Ondes, Les";
  t.sortAlbumArtist = @"Various";
  t.sortAlbum = @"Nights";
  t.sortComposer = @"Ondes";
  t.startTime = 1500;
  t.stopTime = 200000;
  t.bookmarkable = YES;
  t.bookmarkTime = 61000;
  t.equalizer = @"Jazz";
  t.volumeAdjustment = -51;
  t.disabled = YES;
  t.lyrics = @"line one\nline two";
  t.loudness = -1234;
  [t setPath: @"/music/Les Ondes/Nuits/07 Caf\u00e9.flac"];
  [t.extraProperties setObject: @"kept" forKey: @"Some Future Key"];
  return t;
}

static BOOL sameTrack(SLTrack *a, SLTrack *b)
{
  NSArray *keys = @[@"trackID", @"persistentID", @"name", @"artist", @"albumArtist", @"album",
    @"genre", @"composer", @"comments", @"kind", @"size", @"totalTime", @"discNumber",
    @"discCount", @"trackNumber", @"trackCount", @"year", @"bitRate", @"sampleRate",
    @"dateModified", @"dateAdded", @"playCount", @"playDate", @"rating", @"location",
    @"trackType", @"podcast", @"hasArtwork", @"extraProperties", @"grouping", @"bpm",
    @"skipCount", @"skipDate", @"compilation", @"sortName", @"sortArtist", @"sortAlbumArtist",
    @"sortAlbum", @"sortComposer", @"startTime", @"stopTime", @"bookmarkable", @"bookmarkTime",
    @"equalizer", @"volumeAdjustment", @"disabled", @"lyrics", @"loudness"];
  NSEnumerator *e = [keys objectEnumerator];
  NSString *key;
  while ((key = [e nextObject]) != nil)
    {
      id x = [a valueForKey: key];
      id y = [b valueForKey: key];
      if (x != y && ![x isEqual: y])
        {
          NSLog(@"%@ differs: %@ / %@", key, x, y);
          return NO;
        }
    }
  return YES;
}

static NSString *fixture(void)
{
  return [[[NSString stringWithUTF8String: __FILE__] stringByDeletingLastPathComponent]
    stringByAppendingPathComponent: @"Fixtures/sample-export.xml"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("round trip")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    lib.musicFolder = @"file:///music/";
    [lib.extraProperties setObject: @"top" forKey: @"Unknown Top"];
    SLTrack *full = [lib addTrack: fullTrack()];
    SLTrack *plain = [[SLTrack new] autorelease];
    [plain setPath: @"/music/plain.mp3"];
    plain = [lib addTrack: plain];
    SLTrack *pod = [[SLTrack new] autorelease];
    pod.name = @"Episode";
    pod.podcast = YES;
    [pod setPath: @"/podcasts/e1.mp3"];
    pod = [lib addTrack: pod];

    SLPlaylist *mix = [lib addPlaylistNamed: @"Mix" smartRules: nil];
    [lib addTracks: @[plain, full, plain] toPlaylist: mix atIndex: NSNotFound];
    [mix.extraProperties setObject: @3 forKey: @"Unknown Playlist Key"];
    SLSmartRules *rules = [[SLSmartRules new] autorelease];
    rules.matchAll = NO;
    [rules.rules addObject: [SLSmartRule ruleWithField: SLRuleFieldRatingName
                                                    op: SLRuleOpGreaterThan value: @"2"]];
    [rules.rules addObject: [SLSmartRule ruleWithField: SLRuleFieldGenre
                                                    op: SLRuleOpIs value: @"Chanson"]];
    rules.limited = YES;
    rules.limitAmount = 2.5;
    rules.limitUnit = SLLimitHours;
    rules.limitSelectedBy = SLSelectMostPlayed;
    SLPlaylist *smart = [lib addPlaylistNamed: @"Good" smartRules: rules];
    [lib.preservedPlaylists addObject: @{@"Name": @"Movies", @"Movies": @YES,
                                         @"Playlist ID": @77}];

    NSString *path = tempPath(@"lib.xml");
    NSString *backup = tempPath(@"lib-previous.xml");
    NSError *error = nil;
    PASS([SLLibraryFormat writeLibrary: lib toPath: path backupPath: backup
                    applicationVersion: @"9.8" error: &error], "the library is written");
    PASS(![fm fileExistsAtPath: backup], "the first time there is nothing to keep");
    NSString *xml = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding
                                                 error: NULL];
    PASS([xml rangeOfString: @"<key>Major Version</key>"].location != NSNotFound
         && [xml rangeOfString: @"<key>Tracks</key>"].location != NSNotFound,
         "as an XML property list in the library schema");
    PASS([xml rangeOfString: @"<string>9.8</string>"].location != NSNotFound,
         "with this program's version");
    PASS([xml rangeOfString: @"<key>Rating</key>\n\t\t\t\t<integer>60</integer>"].location != NSNotFound
         || [xml rangeOfString: @"<integer>60</integer>"].location != NSNotFound,
         "ratings as 0-100 integers");
    PASS([xml rangeOfString: @"file:///music/Les%20Ondes/"].location != NSNotFound,
         "locations as file URLs");
    PASS([xml rangeOfString: @"<key>Podcast</key>"].location != NSNotFound
         && [xml rangeOfString: @"<true/>"].location != NSNotFound, "flags as booleans");
    PASS([xml rangeOfString: @"DOCTYPE"].location == NSNotFound, "without a document type");

    SLLibrary *back = [SLLibraryFormat readLibraryAtPath: path error: &error];
    PASS(back != nil, "it reads back");
    PASS([back count] == 3, "with every song");
    PASS(sameTrack([back trackWithID: full.trackID], full), "every field of a song is kept");
    PASS(sameTrack([back trackWithID: plain.trackID], plain), "and of a song with few tags");
    PASS([[back trackWithID: pod.trackID] podcast], "a podcast episode stays one");
    PASS_EQUAL(back.libraryPersistentID, lib.libraryPersistentID, "the library's ID is kept");
    PASS_EQUAL(back.musicFolder, @"file:///music/", "and its music folder");
    PASS_EQUAL([back.extraProperties objectForKey: @"Unknown Top"], @"top",
               "an unknown top-level key is kept");
    PASS([[back playlists] count] == 2, "the user's playlists come back, the built-in ones not");
    SLPlaylist *mixBack = [back playlistWithID: mix.playlistID];
    PASS_EQUAL(mixBack.trackIDs, mix.trackIDs, "a playlist keeps its order and repeats");
    PASS_EQUAL(mixBack.persistentID, mix.persistentID, "and its persistent ID");
    PASS_EQUAL([mixBack.extraProperties objectForKey: @"Unknown Playlist Key"], @3,
               "and keys this program does not know");
    SLPlaylist *smartBack = [back playlistWithID: smart.playlistID];
    PASS(smartBack.smartRules != nil && !smartBack.smartRules.matchAll
         && [smartBack.smartRules.rules count] == 2, "smart rules come back");
    PASS(smartBack.smartRules.limited && smartBack.smartRules.limitAmount == 2.5
         && [smartBack.smartRules.limitUnit isEqual: SLLimitHours]
         && [smartBack.smartRules.limitSelectedBy isEqual: SLSelectMostPlayed],
         "with their limit");
    PASS_EQUAL([[smartBack.smartRules.rules objectAtIndex: 1] value], @"Chanson",
               "and their values");
    PASS_EQUAL(smartBack.trackIDs, (@[@(full.trackID)]), "the smart playlist has its songs");
    PASS([back.preservedPlaylists count] == 1
         && [[[back.preservedPlaylists objectAtIndex: 0] objectForKey: @"Name"] isEqual: @"Movies"],
         "another program's built-in list is kept as it was");

    NSData *first = [NSData dataWithContentsOfFile: path];
    [lib renamePlaylist: mix to: @"Mix 2"];
    PASS([SLLibraryFormat writeLibrary: lib toPath: path backupPath: backup
                    applicationVersion: @"9.8" error: &error], "written again");
    PASS([[NSData dataWithContentsOfFile: backup] isEqual: first],
         "the previous file is kept as the backup");
    [fm removeItemAtPath: path error: NULL];
    [fm removeItemAtPath: backup error: NULL];
  END_SET("round trip")

  START_SET("importing another program's export")
    NSError *error = nil;
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLImportReport *report = [SLLibraryFormat importLibraryAtPath: fixture() into: lib
                                                            error: &error];
    PASS(report != nil, "the sample export imports");
    PASS(report.tracksAdded == 3 && [lib count] == 3, "with its three songs");
    PASS([report.missingFiles count] == 3, "whose files are reported missing here");
    PASS_EQUAL([report.missingFiles objectAtIndex: 0],
               @"/home/listener/Music/Library/The Harbor Lights/Coastal Songs/01 Morning Tide.mp3",
               "by their path, escapes and host resolved");
    SLTrack *tide = [lib trackWithPersistentID: @"0F1E2D3C4B5A6978"];
    PASS(tide != nil, "persistent IDs are kept");
    PASS_EQUAL(tide.name, @"Morning Tide", "names");
    PASS(tide.rating == 80 && [tide stars] == 4, "ratings, 80 being four stars");
    PASS(tide.playCount == 12 && tide.totalTime == 215000 && tide.trackCount == 10,
         "numbers");
    PASS_EQUAL(tide.playDate, [NSDate dateWithString: @"2007-09-12 20:00:00 +0000"],
               "the UTC play date");
    PASS([tide.extraProperties objectForKey: @"Play Date"] == nil,
         "the older play date is not kept twice");
    PASS_EQUAL([tide.extraProperties objectForKey: @"File Type"], @1297106739,
             "keys this program does not know are kept with the song");
    PASS_EQUAL(tide.location,
               @"file:///home/listener/Music/Library/The%20Harbor%20Lights/Coastal%20Songs/01%20Morning%20Tide.mp3",
               "the location is a plain file URL now");

    PASS([[lib playlists] count] == 2 && report.playlistsAdded == 2,
         "the normal and the smart playlist are imported, the built-in ones not");
    SLPlaylist *trip = [[lib playlists] objectAtIndex: 0];
    PASS_EQUAL(trip.name, @"Road Trip", "the normal playlist");
    NSArray *tripNames = [[lib tracksOfPlaylist: trip] valueForKey: @"name"];
    PASS_EQUAL(tripNames, (@[@"Night Drive", @"Morning Tide"]),
               "keeps its order; an item without a song is dropped");
    SLPlaylist *top = [[lib playlists] objectAtIndex: 1];
    PASS([top isSmart] && top.foreignSmart && top.smartRules == nil,
         "the smart playlist is known as one, its rules unread");
    PASS([[lib tracksOfPlaylist: top] count] == 2, "and keeps the songs it had");
    PASS([[top.extraProperties objectForKey: @"Smart Info"] isKindOfClass: [NSData class]],
         "its rules data is kept");

    NSString *path = tempPath(@"imported.xml");
    [SLLibraryFormat writeLibrary: lib toPath: path backupPath: nil
               applicationVersion: @"1.0" error: NULL];
    SLLibrary *back = [SLLibraryFormat readLibraryAtPath: path error: NULL];
    SLPlaylist *topBack = [[back playlists] objectAtIndex: 1];
    PASS([[topBack.extraProperties objectForKey: @"Smart Criteria"]
           isEqual: [top.extraProperties objectForKey: @"Smart Criteria"]] && topBack.foreignSmart,
         "and written back for the program that can read it");
    [fm removeItemAtPath: path error: NULL];

    SLSmartRules *mine = [[SLSmartRules new] autorelease];
    [lib setSmartRules: mine ofPlaylist: top];
    PASS(!top.foreignSmart && [top.extraProperties objectForKey: @"Smart Info"] == nil,
         "new rules replace the foreign rules data, which would contradict them");

    SLImportReport *again = [SLLibraryFormat importLibraryAtPath: fixture() into: lib
                                                           error: NULL];
    PASS(again.tracksAdded == 0 && again.tracksMerged == 3 && [lib count] == 3,
         "importing it again adds no song twice");
  END_SET("importing another program's export")

  START_SET("merging into songs the library has")
    NSString *file = tempPath(@"song.mp3");
    [@"not really audio" writeToFile: file atomically: YES encoding: NSUTF8StringEncoding
                               error: NULL];
    SLLibrary *other = [[SLLibrary new] autorelease];
    SLTrack *t = [[SLTrack new] autorelease];
    [t setPath: file];
    t.playCount = 9;
    t.rating = 100;
    [other addTrack: t];
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *mine = [[SLTrack new] autorelease];
    [mine setPath: file];
    mine.playCount = 2;
    mine = [lib addTrack: mine];
    SLImportReport *report = [SLLibraryFormat importLibrary: other into: lib];
    PASS(report.tracksMerged == 1 && [report.missingFiles count] == 0,
         "a song whose file is here is merged, not missing");
    PASS(mine.playCount == 9 && mine.rating == 100, "taking the higher play count and the rating");
    [fm removeItemAtPath: file error: NULL];
  END_SET("merging into songs the library has")

  START_SET("folders in the file")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *t = [[SLTrack new] autorelease];
    t.name = @"Song";
    [t setPath: @"/music/song.mp3"];
    t = [lib addTrack: t];
    SLPlaylist *folder = [lib addFolderNamed: @"Moods"];
    SLPlaylist *p = [lib addPlaylistNamed: @"Calm" smartRules: nil];
    [lib addTracks: [NSArray arrayWithObject: t] toPlaylist: p atIndex: NSNotFound];
    [lib movePlaylist: p intoFolder: folder];
    NSString *path = tempPath(@"folders.xml");
    PASS([SLLibraryFormat writeLibrary: lib toPath: path backupPath: nil
                    applicationVersion: @"1.0" error: NULL], "written");
    NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile: path];
    NSDictionary *written = nil;
    NSDictionary *writtenChild = nil;
    for (NSDictionary *d in [plist objectForKey: @"Playlists"]) {
      if ([[d objectForKey: @"Name"] isEqual: @"Moods"]) {
        written = d;
      }
      if ([[d objectForKey: @"Name"] isEqual: @"Calm"]) {
        writtenChild = d;
      }
    }
    PASS([[written objectForKey: @"Folder"] boolValue], "a folder is marked as one");
    PASS([[written objectForKey: @"Playlist Items"] count] == 1,
         "with the songs of its playlists, for other readers");
    PASS_EQUAL([writtenChild objectForKey: @"Parent Persistent ID"], folder.persistentID,
               "a playlist names its folder");
    SLLibrary *back = [SLLibraryFormat readLibraryAtPath: path error: NULL];
    SLPlaylist *folderBack = [back playlistWithPersistentID: folder.persistentID];
    SLPlaylist *pBack = [back playlistWithPersistentID: p.persistentID];
    PASS(folderBack.folder && [folderBack.trackIDs count] == 0, "the folder is read back as one");
    PASS([back parentOfPlaylist: pBack] == folderBack, "the playlist is in it again");
    PASS([[back tracksOfPlaylist: folderBack] count] == 1, "the folder's songs come from its playlist");
    PASS([folderBack.extraProperties objectForKey: @"Folder"] == nil
         && [pBack.extraProperties objectForKey: @"Parent Persistent ID"] == nil,
         "neither key is kept twice");

    // The same library merged into one that has these persistent IDs
    SLImportReport *report = [SLLibraryFormat importLibrary: back into: lib];
    PASS(report.playlistsAdded == 2, "both are added");
    SLPlaylist *newFolder = [[lib playlists] objectAtIndex: 2];
    SLPlaylist *newChild = [[lib playlists] objectAtIndex: 3];
    PASS(newFolder.folder && ![newFolder.persistentID isEqual: folder.persistentID],
         "a clashing folder gets a new persistent ID");
    PASS([lib parentOfPlaylist: newChild] == newFolder, "and its playlist follows it");
    [fm removeItemAtPath: path error: NULL];
  END_SET("folders in the file")

  START_SET("broken files")
    NSError *error = nil;
    PASS([SLLibraryFormat libraryWithData: [@"<html>no</html>" dataUsingEncoding: NSUTF8StringEncoding]
                                   error: &error] == nil && error != nil,
         "something that is not a property list is refused with a reason");
    error = nil;
    PASS(([SLLibraryFormat libraryWithPropertyList: @[@1, @2] error: &error] == nil && error != nil),
         "so is a property list of another shape");
    PASS([SLLibraryFormat libraryWithPropertyList: @{@"Tracks": @"x"} error: NULL] == nil,
         "and one whose tracks are not a dictionary");
    SLLibrary *odd = [SLLibraryFormat libraryWithPropertyList:
      @{@"Major Version": @1,
        @"Tracks": @{@"1": @{@"Track ID": @1, @"Name": @12, @"Rating": @400,
                             @"Location": @"file:///x.mp3"},
                     @"2": @"not a track"},
        @"Playlists": @[@"not a playlist", @{@"Name": @"P", @"Playlist Items": @"bad"}]}
                                                    error: NULL];
    PASS(odd != nil && [odd count] == 1, "odd values are passed over, the rest is read");
    SLTrack *t = [odd trackWithID: 1];
    PASS(t.name == nil && [[t.extraProperties objectForKey: @"Name"] isEqual: @12],
         "a value of the wrong type is kept for its writer, not used");
    PASS(t.rating == 100, "a rating out of range is clamped");
    PASS([[odd playlists] count] == 1 && [[[[odd playlists] objectAtIndex: 0] trackIDs] count] == 0,
         "a playlist with broken items is empty");
    PASS_EQUAL([SLLibraryFormat canonicalFileLocation: @"file://localhost/a%20b/c.mp3"],
               @"file:///a%20b/c.mp3", "a location with a host is made local");
    PASS([SLLibraryFormat canonicalFileLocation: @"http://example.com/x.mp3"] == nil,
         "a web address is not a file");
  END_SET("broken files")

  [arp release];
  return 0;
}
