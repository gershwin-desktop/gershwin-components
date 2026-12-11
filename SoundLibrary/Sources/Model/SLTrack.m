/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLTrack.h"
#include <stdlib.h>

@implementation SLTrack

- (instancetype)init
{
    self = [super init];
    if (self) {
        _trackType = @"File";
        _extraProperties = [NSMutableDictionary dictionary];
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    SLTrack *copy = [[SLTrack allocWithZone:zone] init];
    copy.trackID = _trackID;
    copy.persistentID = _persistentID;
    copy.name = _name;
    copy.artist = _artist;
    copy.albumArtist = _albumArtist;
    copy.album = _album;
    copy.genre = _genre;
    copy.composer = _composer;
    copy.comments = _comments;
    copy.kind = _kind;
    copy.size = _size;
    copy.totalTime = _totalTime;
    copy.discNumber = _discNumber;
    copy.discCount = _discCount;
    copy.trackNumber = _trackNumber;
    copy.trackCount = _trackCount;
    copy.year = _year;
    copy.bitRate = _bitRate;
    copy.sampleRate = _sampleRate;
    copy.dateModified = _dateModified;
    copy.dateAdded = _dateAdded;
    copy.playCount = _playCount;
    copy.playDate = _playDate;
    copy.rating = _rating;
    copy.location = _location;
    copy.trackType = _trackType;
    copy.podcast = _podcast;
    copy.hasArtwork = _hasArtwork;
    for (NSString *key in @[@"grouping", @"bpm", @"skipCount", @"skipDate", @"compilation",
                            @"sortName", @"sortArtist", @"sortAlbumArtist", @"sortAlbum",
                            @"sortComposer", @"startTime", @"stopTime", @"bookmarkable",
                            @"bookmarkTime", @"equalizer", @"volumeAdjustment", @"disabled",
                            @"lyrics", @"loudness"]) {
        [copy setValue:[self valueForKey:key] forKey:key];
    }
    copy.extraProperties = [_extraProperties mutableCopy];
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
