/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerMediaInfo_h
#define PlayerMediaInfo_h

#import <Foundation/Foundation.h>

/**
 * The tags and the cover picture of a local media file, read with the
 * FFmpeg that also plays it, so what is shown matches what plays on every
 * platform.
 */
@interface PlayerMediaInfo : NSObject
{
    NSDictionary *_tags;
    NSData *_artwork;
    NSTimeInterval _duration;
    NSInteger _bitRate;
    NSInteger _sampleRate;
    NSArray *_chapters;
}

/// nil for a file that cannot be read, and for stream URLs: probing them
/// would wait on the network.
+ (instancetype)infoForItem:(NSString *)item;

/// Also reads the streams' parameters (duration, bit and sample rate)
/// as exactly as FFmpeg can, which decodes a little of the file: for a
/// music library importing in the background rather than for playback.
+ (instancetype)detailedInfoForItem:(NSString *)item;

- (NSString *)title;
- (NSString *)artist;
- (NSString *)album;
- (NSString *)genre;
- (NSString *)composer;
/// The album's artist, nil if the file names none (unlike -artist, which
/// falls back to it).
- (NSString *)albumArtist;
/// Every tag of the file, the keys lowercased as FFmpeg names them
/// ("track", "disc", "date", "album_artist"...).
- (NSDictionary *)tags;
/// Seconds, 0 if unknown.
- (NSTimeInterval)duration;
/// Bits per second of the whole file, 0 if unknown.
- (NSInteger)bitRate;
/// Of the first audio stream, 0 if there is none.
- (NSInteger)sampleRate;
/// The chapter marks of the file, in order: dictionaries with "title"
/// (may be empty), "start" and "end" (seconds, NSNumber).  Empty when the
/// file has none.
- (NSArray *)chapters;
/// The embedded cover picture (JPEG or PNG data), nil if there is none.
- (NSData *)artwork;

@end

#endif /* PlayerMediaInfo_h */
