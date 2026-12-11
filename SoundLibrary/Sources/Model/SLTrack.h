/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLTrack_h
#define SLTrack_h

#import <Foundation/Foundation.h>

/**
 * One song (or podcast episode file) in the library: what its tags say,
 * what the library learned about it (plays, rating, dates), and where it
 * is.  Foundation only, so the library and its file format are tested
 * without a window.
 */
@interface SLTrack : NSObject <NSCopying>

/// Unique within one library file; 0 until the library adds the track.
@property (nonatomic, assign) NSInteger trackID;
/// 16 hex digits, stable across launches and exports.
@property (nonatomic, copy) NSString *persistentID;

@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *albumArtist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSString *genre;
@property (nonatomic, copy) NSString *composer;
@property (nonatomic, copy) NSString *comments;
/// "MPEG audio file", "FLAC audio file"...
@property (nonatomic, copy) NSString *kind;

/// Bytes.
@property (nonatomic, assign) long long size;
/// Milliseconds.
@property (nonatomic, assign) NSInteger totalTime;
@property (nonatomic, assign) NSInteger discNumber;
@property (nonatomic, assign) NSInteger discCount;
@property (nonatomic, assign) NSInteger trackNumber;
@property (nonatomic, assign) NSInteger trackCount;
@property (nonatomic, assign) NSInteger year;
/// Kilobits per second.
@property (nonatomic, assign) NSInteger bitRate;
/// Hertz.
@property (nonatomic, assign) NSInteger sampleRate;

@property (nonatomic, copy) NSDate *dateModified;
@property (nonatomic, copy) NSDate *dateAdded;
@property (nonatomic, assign) NSInteger playCount;
@property (nonatomic, copy) NSDate *playDate;
/// 0 to 100 in steps of 20: 20 per star.
@property (nonatomic, assign) NSInteger rating;

/// A file:// URL for a file, the address for a stream.
@property (nonatomic, copy) NSString *location;
/// "File" or "URL".
@property (nonatomic, copy) NSString *trackType;
@property (nonatomic, assign) BOOL podcast;
/// The file has a picture, kept in the library's artwork folder.
@property (nonatomic, assign) BOOL hasArtwork;

@property (nonatomic, copy) NSString *grouping;
@property (nonatomic, assign) NSInteger bpm;
@property (nonatomic, assign) NSInteger skipCount;
@property (nonatomic, copy) NSDate *skipDate;
/// Part of an album by various artists: listed under the album alone.
@property (nonatomic, assign) BOOL compilation;
// What the song sorts by instead of the name shown ("Beatles" for
// "The Beatles"); empty means the shown name
@property (nonatomic, copy) NSString *sortName;
@property (nonatomic, copy) NSString *sortArtist;
@property (nonatomic, copy) NSString *sortAlbumArtist;
@property (nonatomic, copy) NSString *sortAlbum;
@property (nonatomic, copy) NSString *sortComposer;
/// Where playing starts and stops, in milliseconds; 0 for the ends.
@property (nonatomic, assign) NSInteger startTime;
@property (nonatomic, assign) NSInteger stopTime;
/// Playing resumes where it was left (audiobooks, long episodes).
@property (nonatomic, assign) BOOL bookmarkable;
@property (nonatomic, assign) NSInteger bookmarkTime;
/// The equalizer preset the song plays with, nil for the current one.
@property (nonatomic, copy) NSString *equalizer;
/// -255 to 255, as the library file keeps it (255: +100%).
@property (nonatomic, assign) NSInteger volumeAdjustment;
/// Unchecked: skipped when playing through a list.
@property (nonatomic, assign) BOOL disabled;
@property (nonatomic, copy) NSString *lyrics;
/// Its file was looked for and not found.  Not kept in the library file.
@property (nonatomic, assign) BOOL missing;
/// How loud the song sounds, in hundredths of LUFS; 0 while not measured.
@property (nonatomic, assign) NSInteger loudness;

/// What a library file holds for the track that this class has no
/// property for; written back unchanged so no reader loses data.
@property (nonatomic, strong) NSMutableDictionary *extraProperties;

// Which file the location named when it was last seen, so a file moved
// or renamed on disk can be found again.  0 while not known.  Kept in
// the library database, not in the library file, whose format other
// programs read.
@property (nonatomic, assign) unsigned long long fileDevice;
@property (nonatomic, assign) unsigned long long fileInode;
/// Bytes on disk (the "Size" above is what the library file says).
@property (nonatomic, assign) long long fileSize;
/// Seconds since the reference date.
@property (nonatomic, assign) NSTimeInterval fileModified;

/// Bumped by every change of a kept value (not of missing), so the
/// library database writes only the songs that changed.
@property (nonatomic, readonly) NSUInteger revision;
/// The song's row in the library database, 0 while it has none.  Not
/// copied: a copy is another song to the database.
@property (nonatomic, assign) long long storeRow;
/// The revision last written to the database.
@property (nonatomic, assign) NSUInteger storedRevision;

/// The local path of a file location, nil for anything else.
- (NSString *)path;
- (void)setPath:(NSString *)path;
/// 0 to 5.
- (NSInteger)stars;
- (void)setStars:(NSInteger)stars;
/// The album artist, else the artist: who an album is listed under.
- (NSString *)displayAlbumArtist;
/// Every value of the other track becomes this one's (for undo).
- (void)takeValuesOfTrack:(SLTrack *)other;
/// The name, else the file name without extension.
- (NSString *)displayName;

/// A new random 16 digit identifier.
+ (NSString *)makePersistentID;

@end

#endif /* SLTrack_h */
