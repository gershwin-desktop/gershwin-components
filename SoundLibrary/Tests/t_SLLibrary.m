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

  [arp release];
  return 0;
}
