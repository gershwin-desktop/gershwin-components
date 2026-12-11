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

/// What a library file holds for the track that this class has no
/// property for; written back unchanged so no reader loses data.
@property (nonatomic, strong) NSMutableDictionary *extraProperties;

/// The local path of a file location, nil for anything else.
- (NSString *)path;
- (void)setPath:(NSString *)path;
/// 0 to 5.
- (NSInteger)stars;
- (void)setStars:(NSInteger)stars;
/// The album artist, else the artist: who an album is listed under.
- (NSString *)displayAlbumArtist;
/// The name, else the file name without extension.
- (NSString *)displayName;

/// A new random 16 digit identifier.
+ (NSString *)makePersistentID;

@end

#endif /* SLTrack_h */
