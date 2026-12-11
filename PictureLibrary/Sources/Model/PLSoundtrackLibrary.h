/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSoundtrackLibrary_h
#define PLSoundtrackLibrary_h

#import <Foundation/Foundation.h>

/// A song of the music library a slideshow can play.
@interface PLSoundtrackSong : NSObject
@property (nonatomic, assign) int64_t trackID;
@property (nonatomic, copy) NSString *name;
/// The album's artist when it has one, else the song's.
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSString *path;
/// 0 when the library does not know.
@property (nonatomic, assign) double seconds;
@end

/// A playlist of the music library and the songs it holds, in order.
@interface PLSoundtrackPlaylist : NSObject
@property (nonatomic, copy) NSString *persistentID;
@property (nonatomic, copy) NSString *name;
/// PLSoundtrackSong, only the songs a slideshow can play.
@property (nonatomic, copy) NSArray *songs;
@end

/**
 * The playlists and songs of SoundLibrary's library, read from its
 * database and never written: the database is opened read-only, read in
 * one go and closed again.  A library that is missing, busy, damaged or
 * of a layout this version does not know gives no soundtrack rather
 * than a guess.
 */
@interface PLSoundtrackLibrary : NSObject

/// Where SoundLibrary keeps its database for this user.
+ (NSString *)defaultPath;

/// The library in the database at PATH; nil with ERROR when it cannot be
/// read.
+ (instancetype)libraryAtPath:(NSString *)path error:(NSError **)error;

/// The songs on disk the library knows of (podcasts and streams left
/// out), by artist, album and track.
@property (nonatomic, readonly) NSArray *songs;
/// The playlists that have songs, in the library's order.
@property (nonatomic, readonly) NSArray *playlists;

/// The songs of IDS (NSNumber) that the library has, in that order.
- (NSArray *)songsWithIDs:(NSArray *)ids;
- (PLSoundtrackPlaylist *)playlistWithPersistentID:(NSString *)persistentID;

@end

/// The songs of SONGS whose files are there.
NSArray *PLSoundtrackPlayableSongs(NSArray *songs);
/// How long SONGS play one after the other, as far as known.
double PLSoundtrackLength(NSArray *songs);

#endif /* PLSoundtrackLibrary_h */
