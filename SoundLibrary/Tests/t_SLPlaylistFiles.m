/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLPlaylistFiles.m - M3U and PLS files written and read back, files
 * from other programs, and a playlist exported as a library file of its
 * own.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLPlaylistFiles.h"
#import "SLLibrary.h"
#import "SLLibraryFormat.h"
#import "SLPlaylist.h"
#import "SLTrack.h"

static SLTrack *song(NSString *artist, NSString *name, NSInteger ms, NSString *path)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.artist = artist;
  t.name = name;
  t.totalTime = ms;
  [t setPath: path];
  return t;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("types")
    PASS(SLPlaylistFileTypeForPath(@"/a/Mix.M3U") == SLPlaylistFileM3U, "m3u in any case");
    PASS(SLPlaylistFileTypeForPath(@"x.m3u8") == SLPlaylistFileM3U, "m3u8");
    PASS(SLPlaylistFileTypeForPath(@"x.pls") == SLPlaylistFilePLS, "pls");
    PASS(SLPlaylistFileTypeForPath(@"x.xml") == SLPlaylistFileUnknown, "anything else");
  END_SET("types")

  START_SET("writing and reading back")
    SLTrack *a = song(@"Mara Quinn", @"Late Set", 125400, @"/music/Mara Quinn/02 Late Set.flac");
    SLTrack *b = song(nil, @"Two\nLines", 0, @"/music/Two Lines.mp3");
    SLTrack *stream = [[SLTrack new] autorelease];
    stream.name = @"Station";
    stream.location = @"http://radio.example/stream";
    SLTrack *nothing = [[SLTrack new] autorelease];
    nothing.name = @"No file";
    NSArray *tracks = [NSArray arrayWithObjects: a, b, stream, nothing, nil];

    NSString *m3u = SLPlaylistFileText(tracks, SLPlaylistFileM3U);
    PASS([m3u hasPrefix: @"#EXTM3U\n"], "an extended M3U file");
    PASS([m3u rangeOfString: @"#EXTINF:125,Mara Quinn - Late Set\n/music/Mara Quinn/02 Late Set.flac\n"].location != NSNotFound,
         "with the length in seconds, the artist and the name");
    PASS([m3u rangeOfString: @"#EXTINF:-1,Two Lines\n"].location != NSNotFound,
         "an unknown length is -1, a title stays on one line");
    PASS([m3u rangeOfString: @"No file"].location == NSNotFound, "a song without a file is left out");
    NSArray *expected = [NSArray arrayWithObjects: @"/music/Mara Quinn/02 Late Set.flac",
                         @"/music/Two Lines.mp3", @"http://radio.example/stream", nil];
    PASS_EQUAL(SLPlaylistFileEntries(m3u, SLPlaylistFileM3U, @"/elsewhere"), expected,
               "read back, in order");

    NSString *pls = SLPlaylistFileText(tracks, SLPlaylistFilePLS);
    PASS([pls hasPrefix: @"[playlist]\n"] && [pls rangeOfString: @"NumberOfEntries=3\n"].location != NSNotFound
         && [pls rangeOfString: @"Version=2"].location != NSNotFound, "a PLS file with its count");
    PASS([pls rangeOfString: @"File1=/music/Mara Quinn/02 Late Set.flac\nTitle1=Mara Quinn - Late Set\nLength1=125\n"].location != NSNotFound,
         "entries numbered from 1");
    PASS_EQUAL(SLPlaylistFileEntries(pls, SLPlaylistFilePLS, @"/elsewhere"), expected, "read back too");
  END_SET("writing and reading back")

  START_SET("files from other programs")
    NSString *m3u = @"\uFEFF#EXTM3U\r\n#EXTINF:200,Someone - Song\r\nSub/song one.mp3\r\n\r\n"
                    @"../Other/b.ogg\r\nfile:///music/c%20d.flac\r\nD:\\Music\\e.mp3\r\n# a comment\r\n";
    NSArray *entries = SLPlaylistFileEntries(m3u, SLPlaylistFileM3U, @"/home/me/Lists");
    NSArray *expected = [NSArray arrayWithObjects: @"/home/me/Lists/Sub/song one.mp3",
                         @"/home/me/Other/b.ogg", @"/music/c d.flac", @"/home/me/Lists/Music/e.mp3", nil];
    PASS_EQUAL(entries, expected,
               "a byte order mark, CR LF, relative paths, file URLs and backslashes are understood");
    NSString *pls = @"[Playlist]\nnumberofentries=2\nFile2=/b.mp3\nFile1 = /a.mp3\nTitle1=A\n";
    expected = [NSArray arrayWithObjects: @"/a.mp3", @"/b.mp3", nil];
    PASS_EQUAL(SLPlaylistFileEntries(pls, SLPlaylistFilePLS, nil), expected,
               "PLS entries go by their numbers, spaces around = allowed");
    PASS([SLPlaylistFileEntries(@"relative.mp3", SLPlaylistFileM3U, nil) count] == 0,
         "a relative path needs a folder");

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: @"t_SLPlaylistFiles.m3u"];
    const unsigned char latin[] = { '/', 'm', 0xFC, '.', 'm', 'p', '3', '\n' };
    [[NSData dataWithBytes: latin length: sizeof(latin)] writeToFile: path atomically: NO];
    PASS_EQUAL(SLReadPlaylistFile(path), @"/m\u00FC.mp3\n", "a Latin-1 file is read too");
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  END_SET("files from other programs")

  START_SET("a playlist as a library file of its own")
    SLLibrary *lib = [[SLLibrary new] autorelease];
    SLTrack *a = [lib addTrack: song(@"X", @"A", 1000, @"/m/a.mp3")];
    SLTrack *b = [lib addTrack: song(@"X", @"B", 1000, @"/m/b.mp3")];
    [lib addTrack: song(@"Y", @"C", 1000, @"/m/c.mp3")];
    SLPlaylist *folder = [lib addFolderNamed: @"F"];
    SLPlaylist *p = [lib addPlaylistNamed: @"Two" smartRules: nil];
    [lib addTracks: [NSArray arrayWithObjects: b, a, nil] toPlaylist: p atIndex: NSNotFound];
    [lib movePlaylist: p intoFolder: folder];
    NSData *data = [SLLibraryFormat dataForPlaylist: p ofLibrary: lib applicationVersion: @"1.0"];
    NSDictionary *plist = [NSPropertyListSerialization propertyListWithData: data options: 0
                                                                     format: NULL error: NULL];
    PASS([[plist objectForKey: @"Tracks"] count] == 2, "only the playlist's songs");
    PASS([[plist objectForKey: @"Playlists"] count] == 1, "and only the playlist");
    PASS([[[plist objectForKey: @"Playlists"] lastObject] objectForKey: @"Parent Persistent ID"] == nil,
         "without the folder it was in");
    SLLibrary *other = [[SLLibrary new] autorelease];
    SLImportReport *report = [SLLibraryFormat importLibrary: [SLLibraryFormat libraryWithData: data error: NULL]
                                                       into: other];
    PASS(report.tracksAdded == 2 && report.playlistsAdded == 1, "another library takes it in");
    SLPlaylist *back = [[other playlists] lastObject];
    PASS_EQUAL([[other tracksOfPlaylist: back] valueForKey: @"name"], ([NSArray arrayWithObjects: @"B", @"A", nil]),
               "in its order");
    PASS([other parentOfPlaylist: back] == nil, "at the top");
    data = [SLLibraryFormat dataForPlaylist: folder ofLibrary: lib applicationVersion: @"1.0"];
    plist = [NSPropertyListSerialization propertyListWithData: data options: 0 format: NULL error: NULL];
    PASS([[plist objectForKey: @"Tracks"] count] == 2
         && [[[plist objectForKey: @"Playlists"] lastObject] objectForKey: @"Folder"] == nil,
         "a folder goes as the list of its songs");
  END_SET("a playlist as a library file of its own")

  [arp release];
  return 0;
}
