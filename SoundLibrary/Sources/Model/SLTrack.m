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
