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
 * Where the library lives on disk and keeping it there: the library file
 * in the user's Library/SoundLibrary folder (or the folder the
 * SoundLibraryDirectory default names, for tests), saved a moment after
 * each change and at quit, the previous file kept as a backup, and the
 * pictures of the songs in an Artwork folder beside it.
 */
@interface SLLibraryStore : NSObject

@property (nonatomic, readonly) SLLibrary *library;
@property (nonatomic, readonly) NSString *directory;
@property (nonatomic, readonly) NSString *libraryPath;
/// Why the library file could not be read at launch, nil if it could.
@property (nonatomic, readonly) NSString *loadProblem;

+ (NSString *)applicationVersion;

- (instancetype)init;
/// Writes the library now if it changed since the last save.
- (BOOL)saveNow:(NSError **)error;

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
