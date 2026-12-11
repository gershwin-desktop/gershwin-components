/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLTrack.h"
#include <stdlib.h>

// The setters of kept values count changes, so the database can tell a
// changed song from the many that are not without comparing values.  An
// equal value counts as no change: views set what they show back often.
#define SL_OBJECT_SETTER(Setter, ivar, Type) \
- (void)Setter:(Type *)value \
{ \
    if (value == ivar || [value isEqual:ivar]) { \
        return; \
    } \
    ivar = [value copy]; \
    _revision++; \
}

#define SL_SCALAR_SETTER(Setter, ivar, Type) \
- (void)Setter:(Type)value \
{ \
    if (value == ivar) { \
        return; \
    } \
    ivar = value; \
    _revision++; \
}

@implementation SLTrack

SL_SCALAR_SETTER(setTrackID, _trackID, NSInteger)
SL_OBJECT_SETTER(setPersistentID, _persistentID, NSString)
SL_OBJECT_SETTER(setName, _name, NSString)
SL_OBJECT_SETTER(setArtist, _artist, NSString)
SL_OBJECT_SETTER(setAlbumArtist, _albumArtist, NSString)
SL_OBJECT_SETTER(setAlbum, _album, NSString)
SL_OBJECT_SETTER(setGenre, _genre, NSString)
SL_OBJECT_SETTER(setComposer, _composer, NSString)
SL_OBJECT_SETTER(setComments, _comments, NSString)
SL_OBJECT_SETTER(setKind, _kind, NSString)
SL_SCALAR_SETTER(setSize, _size, long long)
SL_SCALAR_SETTER(setTotalTime, _totalTime, NSInteger)
SL_SCALAR_SETTER(setDiscNumber, _discNumber, NSInteger)
SL_SCALAR_SETTER(setDiscCount, _discCount, NSInteger)
SL_SCALAR_SETTER(setTrackNumber, _trackNumber, NSInteger)
SL_SCALAR_SETTER(setTrackCount, _trackCount, NSInteger)
SL_SCALAR_SETTER(setYear, _year, NSInteger)
SL_SCALAR_SETTER(setBitRate, _bitRate, NSInteger)
SL_SCALAR_SETTER(setSampleRate, _sampleRate, NSInteger)
SL_OBJECT_SETTER(setDateModified, _dateModified, NSDate)
SL_OBJECT_SETTER(setDateAdded, _dateAdded, NSDate)
SL_SCALAR_SETTER(setPlayCount, _playCount, NSInteger)
SL_OBJECT_SETTER(setPlayDate, _playDate, NSDate)
SL_SCALAR_SETTER(setRating, _rating, NSInteger)
SL_OBJECT_SETTER(setLocation, _location, NSString)
SL_OBJECT_SETTER(setTrackType, _trackType, NSString)
SL_SCALAR_SETTER(setPodcast, _podcast, BOOL)
SL_SCALAR_SETTER(setHasArtwork, _hasArtwork, BOOL)
SL_OBJECT_SETTER(setGrouping, _grouping, NSString)
SL_SCALAR_SETTER(setBpm, _bpm, NSInteger)
SL_SCALAR_SETTER(setSkipCount, _skipCount, NSInteger)
SL_OBJECT_SETTER(setSkipDate, _skipDate, NSDate)
SL_SCALAR_SETTER(setCompilation, _compilation, BOOL)
SL_OBJECT_SETTER(setSortName, _sortName, NSString)
SL_OBJECT_SETTER(setSortArtist, _sortArtist, NSString)
SL_OBJECT_SETTER(setSortAlbumArtist, _sortAlbumArtist, NSString)
SL_OBJECT_SETTER(setSortAlbum, _sortAlbum, NSString)
SL_OBJECT_SETTER(setSortComposer, _sortComposer, NSString)
SL_SCALAR_SETTER(setStartTime, _startTime, NSInteger)
SL_SCALAR_SETTER(setStopTime, _stopTime, NSInteger)
SL_SCALAR_SETTER(setBookmarkable, _bookmarkable, BOOL)
SL_SCALAR_SETTER(setBookmarkTime, _bookmarkTime, NSInteger)
SL_OBJECT_SETTER(setEqualizer, _equalizer, NSString)
SL_SCALAR_SETTER(setVolumeAdjustment, _volumeAdjustment, NSInteger)
SL_SCALAR_SETTER(setDisabled, _disabled, BOOL)
SL_OBJECT_SETTER(setLyrics, _lyrics, NSString)
SL_SCALAR_SETTER(setLoudness, _loudness, NSInteger)
SL_SCALAR_SETTER(setFileDevice, _fileDevice, unsigned long long)
SL_SCALAR_SETTER(setFileInode, _fileInode, unsigned long long)
SL_SCALAR_SETTER(setFileSize, _fileSize, long long)
SL_SCALAR_SETTER(setFileModified, _fileModified, NSTimeInterval)

// A dictionary is changed by being replaced: nobody edits one in place
- (void)setExtraProperties:(NSMutableDictionary *)extraProperties
{
    _extraProperties = extraProperties;
    _revision++;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _trackType = @"File";
        _extraProperties = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)takeValuesOfTrack:(SLTrack *)other
{
    self.trackID = other.trackID;
    self.persistentID = other.persistentID;
    self.name = other.name;
    self.artist = other.artist;
    self.albumArtist = other.albumArtist;
    self.album = other.album;
    self.genre = other.genre;
    self.composer = other.composer;
    self.comments = other.comments;
    self.kind = other.kind;
    self.size = other.size;
    self.totalTime = other.totalTime;
    self.discNumber = other.discNumber;
    self.discCount = other.discCount;
    self.trackNumber = other.trackNumber;
    self.trackCount = other.trackCount;
    self.year = other.year;
    self.bitRate = other.bitRate;
    self.sampleRate = other.sampleRate;
    self.dateModified = other.dateModified;
    self.dateAdded = other.dateAdded;
    self.playCount = other.playCount;
    self.playDate = other.playDate;
    self.rating = other.rating;
    self.location = other.location;
    self.trackType = other.trackType;
    self.podcast = other.podcast;
    self.hasArtwork = other.hasArtwork;
    for (NSString *key in @[@"grouping", @"bpm", @"skipCount", @"skipDate", @"compilation",
                            @"sortName", @"sortArtist", @"sortAlbumArtist", @"sortAlbum",
                            @"sortComposer", @"startTime", @"stopTime", @"bookmarkable",
                            @"bookmarkTime", @"equalizer", @"volumeAdjustment", @"disabled",
                            @"lyrics", @"loudness"]) {
        [self setValue:[other valueForKey:key] forKey:key];
    }
    self.extraProperties = [other.extraProperties mutableCopy];
    self.fileDevice = other.fileDevice;
    self.fileInode = other.fileInode;
    self.fileSize = other.fileSize;
    self.fileModified = other.fileModified;
}

- (id)copyWithZone:(NSZone *)zone
{
    SLTrack *copy = [[SLTrack allocWithZone:zone] init];
    [copy takeValuesOfTrack:self];
    return copy;
}

- (NSString *)path
{
    if (![_location hasPrefix:@"file://"]) {
        return nil;
    }
    return [[NSURL URLWithString:_location] path];
}

- (void)setPath:(NSString *)path
{
    self.location = path ? [[NSURL fileURLWithPath:path] absoluteString] : nil;
    self.trackType = @"File";
}

- (NSInteger)stars
{
    return MAX(0, MIN(5, (_rating + 10) / 20));
}

- (void)setStars:(NSInteger)stars
{
    self.rating = MAX(0, MIN(5, stars)) * 20;
}

- (NSString *)displayAlbumArtist
{
    return [_albumArtist length] > 0 ? _albumArtist : _artist;
}

- (NSString *)displayName
{
    if ([_name length] > 0) {
        return _name;
    }
    NSString *path = [self path];
    return path ? [[path lastPathComponent] stringByDeletingPathExtension] : _location;
}

+ (NSString *)makePersistentID
{
    // Two 32 bit halves: random() gives only 31 bits each time
    unsigned long long high = ((unsigned long long)random() << 1) ^ (unsigned long long)random();
    unsigned long long low = ((unsigned long long)random() << 1) ^ (unsigned long long)random();
    return [NSString stringWithFormat:@"%08llX%08llX", high & 0xFFFFFFFFULL, low & 0xFFFFFFFFULL];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<SLTrack %ld %@ - %@>", (long)_trackID, _artist, _name];
}

@end
