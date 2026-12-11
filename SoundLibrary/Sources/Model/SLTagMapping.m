/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLTagMapping.h"
#import "SLTrack.h"
#import "SLLoudness.h"
#include <math.h>

NSInteger SLParseNumberPair(NSString *text, NSInteger *count)
{
    if (![text isKindOfClass:[NSString class]]) {
        return 0;
    }
    NSScanner *scanner = [NSScanner scannerWithString:text];
    NSInteger number = 0;
    if (![scanner scanInteger:&number]) {
        return 0;
    }
    NSInteger total = 0;
    if ([scanner scanString:@"/" intoString:NULL] && [scanner scanInteger:&total] && count) {
        *count = MAX(0, total);
    }
    return MAX(0, number);
}

NSInteger SLParseYear(NSString *text)
{
    if (![text isKindOfClass:[NSString class]] || [text length] < 4) {
        return 0;
    }
    NSInteger year = [[text substringToIndex:4] integerValue];
    return (year >= 1000 && year <= 9999) ? year : 0;
}

static NSString *firstTag(NSDictionary *tags, NSArray *keys)
{
    for (NSString *key in keys) {
        NSString *value = tags[key];
        if ([value isKindOfClass:[NSString class]]) {
            value = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([value length] > 0) {
                return value;
            }
        }
    }
    return nil;
}

void SLTrackApplyTags(SLTrack *track, NSDictionary *tags)
{
    NSString *s;
    if ((s = firstTag(tags, @[@"title"]))) {
        track.name = s;
    }
    if ((s = firstTag(tags, @[@"artist", @"performer"]))) {
        track.artist = s;
    }
    // Writers disagree on the album artist's name; FFmpeg passes several on
    if ((s = firstTag(tags, @[@"album_artist", @"albumartist", @"album artist"]))) {
        track.albumArtist = s;
    }
    if ((s = firstTag(tags, @[@"album"]))) {
        track.album = s;
    }
    if ((s = firstTag(tags, @[@"genre"]))) {
        track.genre = s;
    }
    if ((s = firstTag(tags, @[@"composer"]))) {
        track.composer = s;
    }
    if ((s = firstTag(tags, @[@"comment", @"description"]))) {
        track.comments = s;
    }
    NSInteger count = 0;
    NSInteger number = SLParseNumberPair(firstTag(tags, @[@"track", @"tracknumber"]), &count);
    if (number > 0) {
        track.trackNumber = number;
    }
    NSInteger total = SLParseNumberPair(firstTag(tags, @[@"tracktotal", @"totaltracks"]), NULL);
    if (total > 0 || count > 0) {
        track.trackCount = total > 0 ? total : count;
    }
    count = 0;
    number = SLParseNumberPair(firstTag(tags, @[@"disc", @"discnumber"]), &count);
    if (number > 0) {
        track.discNumber = number;
    }
    total = SLParseNumberPair(firstTag(tags, @[@"disctotal", @"totaldiscs"]), NULL);
    if (total > 0 || count > 0) {
        track.discCount = total > 0 ? total : count;
    }
    NSInteger year = SLParseYear(firstTag(tags, @[@"date", @"year", @"originaldate"]));
    if (year > 0) {
        track.year = year;
    }
    if ((s = firstTag(tags, @[@"grouping", @"tit1", @"contentgroup"]))) {
        track.grouping = s;
    }
    if ((s = firstTag(tags, @[@"bpm", @"tbpm", @"tmpo"])) && [s integerValue] > 0) {
        track.bpm = [s integerValue];
    }
    if ((s = firstTag(tags, @[@"compilation", @"tcmp", @"cpil"]))) {
        track.compilation = [s integerValue] > 0 || [[s lowercaseString] isEqual:@"true"];
    }
    // FFmpeg names ID3 lyrics after their language: "lyrics-eng"
    NSMutableArray *lyricsKeys = [NSMutableArray arrayWithObjects:@"lyrics", @"unsyncedlyrics", nil];
    for (NSString *key in [[tags allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if ([key hasPrefix:@"lyrics-"]) {
            [lyricsKeys addObject:key];
        }
    }
    if ((s = firstTag(tags, lyricsKeys))) {
        track.lyrics = s;
    }
    // FFmpeg's names for the sort-as tags, then the Vorbis comment ones
    if ((s = firstTag(tags, @[@"title-sort", @"titlesort"]))) {
        track.sortName = s;
    }
    if ((s = firstTag(tags, @[@"artist-sort", @"artistsort"]))) {
        track.sortArtist = s;
    }
    if ((s = firstTag(tags, @[@"album_artist-sort", @"albumartistsort"]))) {
        track.sortAlbumArtist = s;
    }
    if ((s = firstTag(tags, @[@"album-sort", @"albumsort"]))) {
        track.sortAlbum = s;
    }
    if ((s = firstTag(tags, @[@"composer-sort", @"composersort"]))) {
        track.sortComposer = s;
    }
    // A loudness the tags tell spares measuring the song
    double lufs = SLLoudnessFromTags(tags);
    if (!isnan(lufs)) {
        track.loudness = SLStoredLoudness(lufs);
    }
    if ([firstTag(tags, @[@"podcast"]) length] > 0
        || [[firstTag(tags, @[@"genre"]) lowercaseString] isEqual:@"podcast"]) {
        track.podcast = YES;
    }
}

NSString *SLKindForPath(NSString *path)
{
    static NSDictionary *kinds;
    if (kinds == nil) {
        kinds = @{@"mp3": @"MPEG audio file", @"mp2": @"MPEG audio file",
                  @"m4a": @"AAC audio file", @"m4b": @"AAC audio book file", @"aac": @"AAC audio file",
                  @"flac": @"FLAC audio file", @"ogg": @"Ogg Vorbis audio file",
                  @"oga": @"Ogg Vorbis audio file", @"opus": @"Opus audio file",
                  @"wav": @"WAV audio file", @"aif": @"AIFF audio file", @"aiff": @"AIFF audio file",
                  @"wma": @"Windows Media audio file", @"ape": @"Monkey's Audio file",
                  @"wv": @"WavPack audio file", @"mpc": @"Musepack audio file"};
    }
    NSString *kind = kinds[[[path pathExtension] lowercaseString]];
    return kind ?: @"Audio file";
}

NSSet *SLAudioFileExtensions(void)
{
    return [NSSet setWithObjects:@"mp3", @"mp2", @"m4a", @"m4b", @"aac", @"flac", @"ogg", @"oga",
                                 @"opus", @"wav", @"aif", @"aiff", @"wma", @"ape", @"wv", @"mpc", nil];
}
