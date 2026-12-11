/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLSongList.m - what the song list shows: search, sorting with the
 * ties a record collection expects, the column browser, albums for the
 * grid and Album Flow, the items handed to the player, and the tags a
 * file's fields come from.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLSongList.h"
#import "SLTagMapping.h"
#import "SLTrack.h"

static SLTrack *song(NSString *name, NSString *artist, NSString *album, NSInteger disc,
                     NSInteger track, NSString *genre)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.artist = artist;
  t.album = album;
  t.discNumber = disc;
  t.trackNumber = track;
  t.genre = genre;
  [t setPath: [NSString stringWithFormat: @"/m/%@/%@/%@.mp3", artist, album, name]];
  return t;
}

static NSArray *names(NSArray *tracks)
{
  return [tracks valueForKey: @"name"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  SLTrack *b2 = song(@"Second", @"Beacon", @"Shore", 1, 2, @"Rock");
  SLTrack *b1 = song(@"First", @"Beacon", @"Shore", 1, 1, @"Rock");
  SLTrack *b3 = song(@"Bonus", @"Beacon", @"Shore", 2, 1, @"Rock");
  SLTrack *t1 = song(@"Zebra", @"The Aardvarks", @"Animals", 1, 1, @"Pop");
  SLTrack *c1 = song(@"Caf\u00e9", @"Chorus", @"Voices", 0, 3, @"Choral");
  SLTrack *none = song(@"Loose", nil, nil, 0, 0, nil);
  NSArray *all = @[b2, b1, b3, t1, c1, none];

  START_SET("search")
    PASS_EQUAL(names(SLFilterTracks(all, @"beacon")), (@[@"Second", @"First", @"Bonus"]),
               "by artist, ignoring case");
    PASS_EQUAL(names(SLFilterTracks(all, @"shore bonus")), @[@"Bonus"],
               "every word must match somewhere");
    PASS_EQUAL(names(SLFilterTracks(all, @"cafe")), (@[@"Caf\u00e9"]), "accents are ignored");
    PASS([SLFilterTracks(all, @"  ") count] == 6, "blank search shows all");
    PASS([SLFilterTracks(all, @"choral") count] == 1, "genres are searched");
    PASS_EQUAL(names(SLFilterTracksInScope(all, @"chorus", SLSearchArtists)), (@[@"Caf\u00e9"]),
               "the artists scope finds an artist");
    PASS([SLFilterTracksInScope(all, @"shore", SLSearchArtists) count] == 0,
         "and not an album");
    PASS([SLFilterTracksInScope(all, @"shore", SLSearchAlbums) count] == 3, "the albums scope");
    PASS_EQUAL(names(SLFilterTracksInScope(all, @"zeb", SLSearchSongs)), (@[@"Zebra"]),
               "the songs scope looks at names");
    PASS([SLFilterTracksInScope(all, @"beacon", SLSearchSongs) count] == 0,
         "and not at artists");
    SLTrack *comp1 = song(@"Opus", @"Writer", @"Works", 1, 1, nil);
    comp1.composer = @"Hildegard";
    PASS_EQUAL(names(SLFilterTracksInScope(@[comp1, b1], @"hilde", SLSearchComposers)),
               (@[@"Opus"]), "the composers scope");
  END_SET("search")

  START_SET("duplicates")
    SLTrack *d1 = song(@"Tide", @"Harbor", @"One", 1, 1, nil);
    SLTrack *d2 = song(@"tide", @"HARBOR", @"Two", 1, 1, nil);
    SLTrack *d3 = song(@"Tide", @"Elsewhere", @"Three", 1, 1, nil);
    PASS_EQUAL(SLDuplicateTracks(@[d1, b1, d3, d2]), (@[d1, d2]),
               "same name and artist, case ignored, in the order given");
    PASS([SLDuplicateTracks(all) count] == 0, "no duplicates, none shown");
  END_SET("duplicates")

  START_SET("sort-as fields and compilations")
    SLTrack *s1 = song(@"Alpha", @"Zed", @"X", 1, 1, nil);
    SLTrack *s2 = song(@"Beta", @"Young", @"X", 1, 2, nil);
    s1.sortArtist = @"Aaa";
    PASS_EQUAL(names(SLSortTracks(@[s2, s1], SLColumnArtist, YES)), (@[@"Alpha", @"Beta"]),
               "a sort artist puts Zed first");
    s2.sortName = @"0 first";
    PASS_EQUAL(names(SLSortTracks(@[s1, s2], SLColumnName, YES)), (@[@"Beta", @"Alpha"]),
               "a sort name");
    SLTrack *v1 = song(@"Hit A", @"Guest", @"Hits", 1, 1, @"Pop");
    SLTrack *v2 = song(@"Hit B", @"Other", @"Hits", 1, 2, @"Pop");
    v1.compilation = YES;
    v2.compilation = YES;
    PASS_EQUAL(SLBrowserValues(@[b1, v1, v2], SLBrowserArtist), (@[SLCompilationsArtist, @"Beacon"]),
               "compilations are one entry, first among the artists");
    PASS([SLTracksInBrowserColumn(@[b1, v1, v2], SLBrowserArtist,
                                  [NSSet setWithObject: SLCompilationsArtist]) count] == 2,
         "choosing it takes the compilations");
    NSArray *albums = SLAlbumsOfTracks(@[v1, v2]);
    PASS([albums count] == 1, "a compilation is one album, whoever plays");
    PASS_EQUAL([[albums objectAtIndex: 0] artist], @"Various Artists", "by various artists");
    SLTrack *work = song(@"Opus", @"Writer", @"Works", 1, 1, nil);
    work.composer = @"Hildegard";
    PASS_EQUAL(SLBrowserValues(@[work, b1], SLBrowserComposer), (@[@"Hildegard"]),
               "composers in the browser");
  END_SET("sort-as fields and compilations")

  START_SET("sorting")
    PASS_EQUAL(names(SLSortTracks(all, SLColumnArtist, YES)),
               (@[@"Zebra", @"First", @"Second", @"Bonus", @"Caf\u00e9", @"Loose"]),
               "by artist: The is ignored, albums play in disc and track order, no artist last");
    PASS_EQUAL(names(SLSortTracks(all, SLColumnArtist, NO)),
               (@[@"Loose", @"Caf\u00e9", @"First", @"Second", @"Bonus", @"Zebra"]),
               "descending turns the artists round, an album still plays in order");
    PASS_EQUAL(names(SLSortTracks(all, SLColumnName, YES)),
               (@[@"Bonus", @"Caf\u00e9", @"First", @"Loose", @"Second", @"Zebra"]), "by name");
    PASS_EQUAL(names(SLSortTracks(all, SLColumnAlbum, YES)),
               (@[@"Zebra", @"First", @"Second", @"Bonus", @"Caf\u00e9", @"Loose"]), "by album");
    PASS_EQUAL(names(SLSortTracks(all, SLColumnPlaylistOrder, YES)), names(all),
               "a playlist's own order");
    SLTrack *x = song(@"Same", @"A", @"A", 1, 1, nil);
    SLTrack *y = song(@"Same", @"A", @"A", 1, 1, nil);
    NSArray *ties = SLSortTracks(@[y, x], SLColumnName, YES);
    PASS([ties objectAtIndex: 0] == y, "equal songs keep their order");
    t1.rating = 80;
    c1.rating = 20;
    PASS_EQUAL([names(SLSortTracks(all, SLColumnRating, NO)) subarrayWithRange: NSMakeRange(0, 2)],
               (@[@"Zebra", @"Caf\u00e9"]), "by rating, best first");
  END_SET("sorting")

  START_SET("the column browser")
    PASS_EQUAL(SLBrowserValues(all, SLBrowserGenre), (@[@"Choral", @"Pop", @"Rock"]),
               "genres, each once, sorted");
    PASS_EQUAL(SLBrowserValues(all, SLBrowserArtist), (@[@"The Aardvarks", @"Beacon", @"Chorus"]),
               "artists, The ignored");
    NSArray *rock = SLTracksInBrowserSelection(all, [NSSet setWithObject: @"Rock"], nil, nil);
    PASS([rock count] == 3, "a genre narrows the songs");
    PASS_EQUAL(SLBrowserValues(rock, SLBrowserAlbum), @[@"Shore"], "and the albums offered");
    PASS([SLTracksInBrowserSelection(all, [NSSet set], nil, nil) count] == 6,
         "nothing chosen takes everything");
    NSSet *two = [NSSet setWithObjects: @"Pop", @"Choral", nil];
    PASS([SLTracksInBrowserSelection(all, two, [NSSet setWithObject: @"Chorus"], nil) count] == 1,
         "the columns narrow one another");
    SLTrack *comp = song(@"Hit", @"Guest", @"Hits", 1, 1, @"Pop");
    comp.albumArtist = @"Various";
    PASS_EQUAL(SLBrowserValues(@[comp], SLBrowserArtist), @[@"Various"],
               "a compilation is filed under its album artist");
  END_SET("the column browser")

  START_SET("albums and playback items")
    NSArray *sorted = SLSortTracks(all, SLColumnArtist, YES);
    NSArray *albums = SLAlbumsOfTracks(sorted);
    PASS([albums count] == 4, "one album per artist and title");
    PASS_EQUAL([[albums objectAtIndex: 1] title], @"Shore", "in the order of the list");
    PASS([[[albums objectAtIndex: 1] tracks] count] == 3, "with their songs");
    b3.hasArtwork = YES;
    PASS([[albums objectAtIndex: 1] artworkTrack] == b3, "its cover comes from a song that has one");

    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks: @[b1, b2, b1, none]];
    PASS([[items items] count] == 3, "each file once");
    PASS_EQUAL([[items items] objectAtIndex: 0], @"/m/Beacon/Shore/First.mp3", "as paths");
    PASS([items indexOfTrack: b2] == 1 && [items indexOfTrack: c1] == NSNotFound,
         "a song finds its item");
  END_SET("albums and playback items")

  START_SET("tags")
    NSInteger count = -1;
    PASS(SLParseNumberPair(@"3/12", &count) == 3 && count == 12, "3/12");
    count = -1;
    PASS(SLParseNumberPair(@"7", &count) == 7 && count == -1, "a lone number");
    PASS(SLParseNumberPair(@"x", NULL) == 0, "no number");
    SLTrack *x = [[SLTrack new] autorelease];
    SLTrackApplyTags(x, @{@"grouping": @"Movement I", @"tbpm": @"120", @"compilation": @"1",
                          @"lyrics-eng": @"la la", @"artist-sort": @"Band, The",
                          @"albumsort": @"Shore", @"replaygain_track_gain": @"-2.00 dB"});
    PASS_EQUAL(x.grouping, @"Movement I", "grouping");
    PASS(x.bpm == 120, "beats per minute");
    PASS(x.compilation, "a compilation");
    PASS_EQUAL(x.lyrics, @"la la", "lyrics named after their language");
    PASS_EQUAL(x.sortArtist, @"Band, The", "the sort artist");
    PASS_EQUAL(x.sortAlbum, @"Shore", "the sort album, as Vorbis names it");
    PASS(x.loudness == -1600, "the loudness its ReplayGain tag tells");
    PASS(SLParseYear(@"1999-05-01") == 1999 && SLParseYear(@"2004") == 2004
         && SLParseYear(@"99") == 0, "years");
    SLTrack *t = [[SLTrack new] autorelease];
    t.name = @"from the file name";
    SLTrackApplyTags(t, @{@"title": @" Tide ", @"artist": @"Harbor", @"album_artist": @"Various",
                          @"album": @"Coast", @"genre": @"Folk", @"track": @"4/9",
                          @"disc": @"2", @"disctotal": @"3", @"date": @"2005-03-01",
                          @"composer": @"Someone", @"comment": @"live"});
    PASS_EQUAL(t.name, @"Tide", "the title, trimmed");
    PASS_EQUAL(t.albumArtist, @"Various", "the album artist");
    PASS(t.trackNumber == 4 && t.trackCount == 9, "track and count");
    PASS(t.discNumber == 2 && t.discCount == 3, "disc and count from separate tags");
    PASS(t.year == 2005, "the year of the date");
    PASS_EQUAL(t.comments, @"live", "the comment");
    PASS(!t.podcast, "music is not a podcast");
    SLTrackApplyTags(t, @{@"title": @""});
    PASS_EQUAL(t.name, @"Tide", "an empty tag changes nothing");
    SLTrackApplyTags(t, @{@"genre": @"Podcast"});
    PASS(t.podcast, "the podcast genre marks an episode");
    PASS_EQUAL(SLKindForPath(@"/a/b.FLAC"), @"FLAC audio file", "the kind of a file");
    PASS([SLAudioFileExtensions() containsObject: @"opus"], "audio extensions");
  END_SET("tags")

  START_SET("tags to write")
    SLTrack *t = [[SLTrack new] autorelease];
    t.name = @"Late Set";
    t.artist = @"Mara Quinn";
    t.albumArtist = @"Various";
    t.album = @"Blue Hour";
    t.trackNumber = 2;
    t.trackCount = 9;
    t.discNumber = 1;
    t.year = 1998;
    t.bpm = 92;
    t.compilation = YES;
    t.lyrics = @"la la";
    t.sortArtist = @"Quinn, Mara";
    NSDictionary *tags = SLTagsForTrack(t);
    PASS_EQUAL([tags objectForKey: @"track"], @"2/9", "track and count together");
    PASS_EQUAL([tags objectForKey: @"disc"], @"1", "a disc without a count");
    PASS_EQUAL([tags objectForKey: @"date"], @"1998", "the year");
    PASS_EQUAL([tags objectForKey: @"composer"], @"", "an empty field asks for the tag to go");
    SLTrack *back = [[SLTrack new] autorelease];
    SLTrackApplyTags(back, tags);
    PASS([back.name isEqual: t.name] && [back.albumArtist isEqual: t.albumArtist]
         && back.trackNumber == 2 && back.trackCount == 9 && back.discNumber == 1
         && back.year == 1998 && back.bpm == 92 && back.compilation
         && [back.lyrics isEqual: @"la la"] && [back.sortArtist isEqual: @"Quinn, Mara"],
         "what is written reads back the same");

    NSMutableDictionary *existing = [NSMutableDictionary dictionary];
    [existing setObject: @"Old" forKey: @"TITLE"];
    [existing setObject: @"Old Artist" forKey: @"albumartist"];
    [existing setObject: @"7" forKey: @"TRACKTOTAL"];
    [existing setObject: @"words" forKey: @"lyrics-eng"];
    [existing setObject: @"x264" forKey: @"encoder"];
    [existing setObject: @"Someone" forKey: @"composer"];
    NSDictionary *merged = SLMergeTags(existing, tags);
    PASS_EQUAL([merged objectForKey: @"title"], @"Late Set", "a new value replaces the old");
    PASS([merged objectForKey: @"TITLE"] == nil && [merged objectForKey: @"albumartist"] == nil
         && [merged objectForKey: @"TRACKTOTAL"] == nil && [merged objectForKey: @"lyrics-eng"] == nil,
         "other names of the same fields go, in any case");
    PASS([merged objectForKey: @"composer"] == nil, "a cleared field goes");
    PASS_EQUAL([merged objectForKey: @"encoder"], @"x264", "tags this program does not know stay");

    t.year = 1999;
    t.composer = @"Ines Holt";
    t.lyrics = nil;
    NSDictionary *changes = SLTagChanges(tags, SLTagsForTrack(t));
    PASS([changes count] == 3, "only what the edit changed is written");
    PASS_EQUAL([changes objectForKey: @"date"], @"1999", "a changed year");
    PASS_EQUAL([changes objectForKey: @"composer"], @"Ines Holt", "a field that was empty");
    PASS_EQUAL([changes objectForKey: @"lyrics"], @"", "a field emptied asks for the tag to go");
    PASS([SLTagChanges(tags, tags) count] == 0, "no edit, nothing to write");
  END_SET("tags to write")

  [arp release];
  return 0;
}
