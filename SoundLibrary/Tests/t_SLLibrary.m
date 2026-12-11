/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLLibrary.m - the library's rules: IDs, one entry per file, playlists
 * that follow removals, reordering, plays and live smart playlists.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLLibrary.h"
#import "SLTrack.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"

static SLTrack *song(NSString *name, NSString *artist)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.artist = artist;
  [t setPath: [NSString stringWithFormat: @"/music/%@ - %@.mp3", artist, name]];
  return t;
}

static NSArray *names(NSArray *tracks)
{
  return [tracks valueForKey: @"name"];
}

@interface ChangeCounter : NSObject
{
@public
  int changes;
}
@end
@implementation ChangeCounter
- (void)changed:(NSNotification *)n { changes++; }
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("tracks")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [lib addTrack: song(@"A", @"X")];
    SLTrack *b = [lib addTrack: song(@"B", @"X")];
    PASS([lib count] == 2, "two songs");
    PASS(a.trackID > 0 && b.trackID > 0 && a.trackID != b.trackID, "each has its own ID");
    PASS([a.persistentID length] == 16, "and a persistent ID of 16 digits");
    PASS(a.dateAdded != nil, "and the date it was added");
    SLTrack *again = [lib addTrack: song(@"A", @"X")];
    PASS(again == a && [lib count] == 2, "the same file is in the library once");
    PASS([lib trackWithID: b.trackID] == b, "found by ID");
    PASS([lib trackWithLocation: b.location] == b, "by location");
    PASS([lib trackWithPersistentID: [b.persistentID lowercaseString]] == b,
         "and by persistent ID, in any case");

    SLTrack *c = song(@"C", @"Y");
    c.trackID = a.trackID;
    [lib addTrack: c];
    PASS(c.trackID != a.trackID, "a taken ID is replaced");
    SLTrack *d = song(@"D", @"Y");
    d.trackID = 5000;
    [lib addTrack: d];
    PASS(d.trackID == 5000, "a free ID is kept");
    PASS([lib nextTrackID] > 5000, "and later IDs come after it");

    SLTrack *pod = song(@"Episode 1", @"Show");
    pod.podcast = YES;
    [lib addTrack: pod];
    PASS([[lib musicTracks] count] == 4 && [[lib podcastTracks] count] == 1,
         "podcast episodes are kept apart from the music");
  END_SET("tracks")

  START_SET("playlists")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [lib addTrack: song(@"A", @"X")];
    SLTrack *b = [lib addTrack: song(@"B", @"X")];
    SLTrack *c = [lib addTrack: song(@"C", @"Y")];
    SLPlaylist *p = [lib addPlaylistNamed: [lib uniquePlaylistName: @"untitled playlist"]
                               smartRules: nil];
    PASS_EQUAL(p.name, @"untitled playlist", "the first new playlist");
    PASS_EQUAL([lib uniquePlaylistName: @"untitled playlist"], @"untitled playlist 2",
               "a second one is numbered");
    [lib addTracks: @[a, b, c] toPlaylist: p atIndex: NSNotFound];
    [lib addTracks: @[a] toPlaylist: p atIndex: 1];
    PASS_EQUAL(names([lib tracksOfPlaylist: p]), (@[@"A", @"A", @"B", @"C"]),
               "songs go where they are dropped, and may come twice");
    [lib moveRows: [NSIndexSet indexSetWithIndex: 3] inPlaylist: p toIndex: 0];
    PASS_EQUAL(names([lib tracksOfPlaylist: p]), (@[@"C", @"A", @"A", @"B"]),
               "a row moves up");
    NSMutableIndexSet *two = [NSMutableIndexSet indexSetWithIndex: 0];
    [two addIndex: 1];
    [lib moveRows: two inPlaylist: p toIndex: 4];
    PASS_EQUAL(names([lib tracksOfPlaylist: p]), (@[@"A", @"B", @"C", @"A"]),
               "rows move down to the end, keeping their order");
    [lib removeRows: [NSIndexSet indexSetWithIndex: 3] fromPlaylist: p];
    PASS_EQUAL(names([lib tracksOfPlaylist: p]), (@[@"A", @"B", @"C"]),
               "a row is removed from the playlist");
    PASS([lib count] == 3, "but the song stays in the library");
    [lib removeTracks: @[b]];
    PASS_EQUAL(names([lib tracksOfPlaylist: p]), (@[@"A", @"C"]),
               "a song removed from the library leaves every playlist");
    [lib renamePlaylist: p to: @"Mix"];
    PASS_EQUAL(p.name, @"Mix", "renamed");
    [lib renamePlaylist: p to: @""];
    PASS_EQUAL(p.name, @"Mix", "an empty name is refused");
    [lib removePlaylist: p];
    PASS([[lib playlists] count] == 0 && [lib count] == 2, "a playlist is deleted, its songs stay");
  END_SET("playlists")

  START_SET("plays and live smart playlists")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [lib addTrack: song(@"A", @"X")];
    [lib addTrack: song(@"B", @"Y")];
    SLSmartRules *rules = [[SLSmartRules new] autorelease];
    [rules.rules addObject: [SLSmartRule ruleWithField: SLRuleFieldPlayCount
                                                    op: SLRuleOpGreaterThan value: @"0"]];
    SLPlaylist *played = [lib addPlaylistNamed: @"Played" smartRules: rules];
    PASS([played isSmart] && [[lib tracksOfPlaylist: played] count] == 0, "nothing played yet");
    NSDate *when = [NSDate dateWithTimeIntervalSince1970: 1000000];
    [lib noteTrackPlayed: a at: when];
    PASS(a.playCount == 1 && [a.playDate isEqual: when], "a play is counted and dated");
    PASS_EQUAL(names([lib tracksOfPlaylist: played]), @[@"A"], "the live smart playlist follows");
    [lib addTracks: @[a] toPlaylist: played atIndex: 0];
    PASS([[lib tracksOfPlaylist: played] count] == 1, "songs cannot be dropped on a smart playlist");

    SLSmartRules *fixed = [[rules copy] autorelease];
    fixed.liveUpdating = NO;
    SLPlaylist *snapshot = [lib addPlaylistNamed: @"Snapshot" smartRules: fixed];
    SLTrack *bTrack = [[lib tracks] objectAtIndex: 1];
    [lib noteTrackPlayed: bTrack at: when];
    PASS_EQUAL(names([lib tracksOfPlaylist: snapshot]), @[@"A"],
               "one that is not live keeps the songs it had");
    [lib setSmartRules: fixed ofPlaylist: snapshot];
    PASS([[lib tracksOfPlaylist: snapshot] count] == 2, "until its rules are set again");
    [lib noteTrackSkipped: a at: when];
    [lib noteTrackSkipped: a at: when];
    PASS(a.skipCount == 2 && [a.skipDate isEqual: when] && a.playCount == 1,
         "skips are counted and dated apart from plays");
  END_SET("plays and live smart playlists")

  START_SET("undoing")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [lib addTrack: song(@"A", @"X")];
    SLTrack *b = [lib addTrack: song(@"B", @"Y")];
    SLTrack *c = [lib addTrack: song(@"C", @"Z")];
    SLPlaylist *mix = [lib addPlaylistNamed: @"Mix" smartRules: nil];
    [lib addTracks: [NSArray arrayWithObjects: b, a, b, c, nil] toPlaylist: mix atIndex: NSNotFound];
    NSInteger bID = b.trackID;
    NSString *bPID = [[b.persistentID copy] autorelease];
    id removed = [lib removeTracksRemembering: [NSArray arrayWithObject: b]];
    PASS([lib count] == 2 && [[lib tracksOfPlaylist: mix] count] == 2, "the song is gone, from the playlist too");
    [lib restoreRemovedTracks: removed];
    PASS([lib count] == 3 && [lib trackWithID: bID] == b && [b.persistentID isEqual: bPID],
         "undoing brings it back with its IDs");
    PASS_EQUAL(names([lib tracksOfPlaylist: mix]), (@[@"B", @"A", @"B", @"C"]),
               "and back in the playlist where it was, as often as it was");

    NSInteger mixID = mix.playlistID;
    SLPlaylist *other = [lib addPlaylistNamed: @"Other" smartRules: nil];
    NSUInteger at = [lib indexOfPlaylist: mix];
    [lib removePlaylist: mix];
    [lib insertPlaylist: mix atIndex: at];
    PASS([lib indexOfPlaylist: mix] == at && mix.playlistID == mixID
         && [lib indexOfPlaylist: other] == at + 1, "a deleted playlist comes back in its place");
    [lib insertPlaylist: mix atIndex: 0];
    PASS([[lib playlists] count] == 2, "but not twice");

    [lib setTrackIDs: [NSArray arrayWithObject: @(c.trackID)] ofPlaylist: mix];
    PASS_EQUAL(names([lib tracksOfPlaylist: mix]), @[@"C"], "a playlist's songs can be set back");

    SLTrack *before = [[a copy] autorelease];
    a.name = @"Changed";
    a.rating = 80;
    a.lyrics = @"words";
    [a takeValuesOfTrack: before];
    PASS([a.name isEqual: @"A"] && a.rating == 0 && a.lyrics == nil, "a song takes back its earlier values");
  END_SET("undoing")

  START_SET("missing files")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [[SLTrack new] autorelease];
    a.name = @"A";
    a.location = @"file:///old/music/Band/One.mp3";
    SLTrack *b = [[SLTrack new] autorelease];
    b.name = @"B";
    b.location = @"file:///old/music/Band/Two.mp3";
    SLTrack *c = [[SLTrack new] autorelease];
    c.name = @"C";
    c.location = @"file:///old/other/Three.mp3";
    SLTrack *d = [[SLTrack new] autorelease];
    d.name = @"D";
    d.location = @"file:///new/music/Band/Two.mp3";
    [lib addTrack: a];
    [lib addTrack: b];
    [lib addTrack: c];
    a.missing = b.missing = c.missing = YES;
    PASS([lib setLocation: @"file:///new/music/Band/One.mp3" ofTrack: a]
         && [lib trackWithLocation: @"file:///new/music/Band/One.mp3"] == a
         && [lib trackWithLocation: @"file:///old/music/Band/One.mp3"] == nil,
         "a song found elsewhere takes its new location");
    a.missing = NO;
    NSSet *onDisk = [NSSet setWithObjects: @"/new/music/Band/Two.mp3", @"/new/other/Three.mp3", nil];
    NSArray *found = [lib relocateMissingTracksFrom: @"/old/music" to: @"/new/music"
                                             exists: ^BOOL(NSString *path) { return [onDisk containsObject: path]; }];
    PASS([found count] == 1 && [found objectAtIndex: 0] == b && !b.missing
         && [b.location isEqual: @"file:///new/music/Band/Two.mp3"],
         "the other missing songs of that folder are found where it went");
    PASS(c.missing && [c.location hasPrefix: @"file:///old/other"], "songs of other folders are left alone");
    [lib addTrack: d];
    PASS(![lib setLocation: @"file:///new/music/Band/Two.mp3" ofTrack: c],
         "a location another song has is refused");
    SLTrack *copy = [[c copy] autorelease];
    PASS(!copy.missing, "being missing is not part of what is kept");
    NSString *from = nil, *to = nil;
    SLFoldersOfMove(@"/old/Music/Band/Album/a.mp3", @"/disk/Band/Album/a.mp3", &from, &to);
    PASS([from isEqual: @"/old/Music"] && [to isEqual: @"/disk"], "a moved folder is told by the path it kept");
    SLFoldersOfMove(@"/old/Music/a.mp3", @"/disk/b.mp3", &from, &to);
    PASS([from isEqual: @"/old/Music"] && [to isEqual: @"/disk"], "a renamed file gives its own folders");
    SLFoldersOfMove(@"/a.mp3", @"/x/a.mp3", &from, &to);
    PASS([from isEqual: @"/"] && [to isEqual: @"/x"], "the root is a folder too");
  END_SET("missing files")

  START_SET("folders")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [lib addTrack: song(@"A", @"X")];
    SLTrack *b = [lib addTrack: song(@"B", @"X")];
    SLTrack *c = [lib addTrack: song(@"C", @"Y")];
    SLPlaylist *folder = [lib addFolderNamed: nil];
    PASS(folder.folder && [folder.name isEqual: @"untitled folder"], "a new folder");
    SLPlaylist *inner = [lib addFolderNamed: @"Inner"];
    SLPlaylist *p1 = [lib addPlaylistNamed: @"One" smartRules: nil];
    SLPlaylist *p2 = [lib addPlaylistNamed: @"Two" smartRules: nil];
    [lib addTracks: @[b, a] toPlaylist: p1 atIndex: NSNotFound];
    [lib addTracks: @[a, c] toPlaylist: p2 atIndex: NSNotFound];
    PASS([lib movePlaylist: inner intoFolder: folder], "a folder goes into a folder");
    PASS([lib movePlaylist: p1 intoFolder: folder] && [lib movePlaylist: p2 intoFolder: inner],
         "playlists go into folders");
    PASS([lib parentOfPlaylist: p2] == inner && [lib parentOfPlaylist: inner] == folder
         && [lib parentOfPlaylist: folder] == nil, "each knows its folder");
    PASS_EQUAL([[lib childrenOfPlaylist: nil] valueForKey: @"name"], (@[@"untitled folder"]),
               "only the outer folder is at the top");
    PASS_EQUAL([[lib childrenOfPlaylist: folder] valueForKey: @"name"], (@[@"Inner", @"One"]),
               "a folder's own playlists, in library order");
    PASS_EQUAL([[lib descendantsOfPlaylist: folder] valueForKey: @"name"], (@[@"Two", @"Inner", @"One"]),
               "everything inside, the deepest first");
    PASS_EQUAL(names([lib tracksOfPlaylist: folder]), (@[@"A", @"C", @"B"]),
               "a folder's songs are its playlists', each once");
    PASS(![lib movePlaylist: folder intoFolder: inner], "a folder cannot go inside itself");
    PASS(![lib movePlaylist: folder intoFolder: folder], "nor into itself");
    PASS(![lib movePlaylist: p1 intoFolder: p2], "a playlist is no folder");
    [lib addTracks: @[c] toPlaylist: folder atIndex: NSNotFound];
    PASS([folder.trackIDs count] == 0, "songs are not added to a folder itself");
    PASS([lib movePlaylist: p2 intoFolder: nil] && [lib parentOfPlaylist: p2] == nil,
         "a playlist goes back to the top");
    p2.parentPersistentID = @"NOSUCHFOLDER";
    PASS([lib parentOfPlaylist: p2] == nil, "a playlist whose folder is gone shows at the top");
    p2.parentPersistentID = folder.persistentID;
    folder.parentPersistentID = inner.persistentID;
    PASS([[lib descendantsOfPlaylist: folder] count] == 3,
         "folders put into each other by a broken file are each visited once");
  END_SET("folders")

  START_SET("change notifications")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    ChangeCounter *counter = [[ChangeCounter new] autorelease];
    [[NSNotificationCenter defaultCenter] addObserver: counter selector: @selector(changed:)
                                                 name: SLLibraryDidChangeNotification object: lib];
    [lib addTrack: song(@"A", @"X")];
    PASS(counter->changes == 1, "a change is announced");
    [lib beginChanges];
    [lib addTrack: song(@"B", @"X")];
    [lib addTrack: song(@"C", @"X")];
    PASS(counter->changes == 1, "changes in a batch wait");
    [lib endChanges];
    PASS(counter->changes == 2, "and are announced once at its end");
    [[NSNotificationCenter defaultCenter] removeObserver: counter];
  END_SET("change notifications")

  START_SET("revisions")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *t = [lib addTrack: song(@"A", @"X")];
    NSUInteger r = t.revision;
    [lib noteTrackPlayed: t at: [NSDate date]];
    PASS(t.revision > r, "a play changes the song's revision");
    r = t.revision;
    t.name = [NSString stringWithFormat: @"%@", @"A"];
    t.rating = t.rating;
    t.missing = YES;
    t.storeRow = 42;
    t.storedRevision = 7;
    PASS(t.revision == r, "an equal value, the missing mark and the store's bookkeeping do not");
    t.fileInode = 1234;
    PASS(t.revision > r, "the file's identity does: the database keeps it");
    SLTrack *c = [[t copy] autorelease];
    PASS(c.fileInode == 1234 && c.storeRow == 0,
         "a copy has the file's identity but no database row of its own");
  END_SET("revisions")

  [arp release];
  return 0;
}
