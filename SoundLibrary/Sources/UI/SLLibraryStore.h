/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLibraryStore_h
#define SLLibraryStore_h

#import <AppKit/AppKit.h>

@class SLLibrary;
@class SLTrack;
@class SLAlbum;

/**
 * Where the library lives on disk and keeping it there, in the user's
 * Library/SoundLibrary folder (or the folder the SoundLibraryDirectory
 * default names, for tests): the library database, which each change is
 * written to a moment later, in the background; the library file, the
 * same library in the format other programs read, written from the
 * database in the background every few minutes after a change and at
 * quit, the previous file kept as a backup; and the pictures of the
 * songs in an Artwork folder.  At the first launch with a library file
 * and no database, the library file goes into the database once.
 */
@interface SLLibraryStore : NSObject

@property (nonatomic, readonly) SLLibrary *library;
@property (nonatomic, readonly) NSString *directory;
/// The library file, for other programs.
@property (nonatomic, readonly) NSString *libraryPath;
/// The library database, the store the program works from.
@property (nonatomic, readonly) NSString *databasePath;
/// Why the library file could not be read at launch, nil if it could.
@property (nonatomic, readonly) NSString *loadProblem;

+ (NSString *)applicationVersion;

- (instancetype)init;
/// Writes what changed into the database, waits for it, and writes the
/// library file if it is behind (at quit).
- (BOOL)saveNow:(NSError **)error;
/// Songs changed without a library change notice (the identity of their
/// files): they are written with the next changes, a moment later.
- (void)setNeedsWrite;

/// The picture of a song, else nil.
- (NSImage *)artworkForTrack:(SLTrack *)track;
/// The picture of a song as stored, else nil.
- (NSData *)artworkDataForTrack:(SLTrack *)track;
/// The picture of an album, else a drawn stand-in.
- (NSImage *)artworkForAlbum:(SLAlbum *)album;
- (NSImage *)placeholderArtwork;
/// The stand-in for a podcast without a picture (yet).
- (NSImage *)placeholderPodcastArtwork;
/// The pictures as the grid and Album Flow show them: read on first use
/// and kept no larger than kSLThumbnailLimit, a few hundred at a time.
- (NSImage *)thumbnailForTrack:(SLTrack *)track;
/// The album's thumbnail, else the drawn stand-in.
- (NSImage *)thumbnailForAlbum:(SLAlbum *)album;
/// The thumbnail of a picture file (a podcast's), nil if unreadable.
- (NSImage *)thumbnailOfFile:(NSString *)path;
- (void)forgetThumbnailOfFile:(NSString *)path;
- (void)storeArtwork:(NSData *)data forTrack:(SLTrack *)track;
- (void)removeArtworkForTracks:(NSArray *)tracks;
/// Deletes the pictures of songs no longer in the library (kept until
/// then so removing songs can be undone).
- (void)pruneArtwork;

/// The folder imported files are copied into, when that is switched on.
- (NSString *)musicFolderPath;
/// Moves where new files are copied to (nil: the default place).  The
/// files already there stay.
- (void)setMusicFolderPath:(NSString *)path;
- (NSString *)defaultMusicFolder;

@end

#endif /* SLLibraryStore_h */
