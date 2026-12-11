/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLTagMapping_h
#define SLTagMapping_h

#import <Foundation/Foundation.h>

@class SLTrack;

/// "3/12" gives 3 and, through count, 12; "7" gives 7 and leaves count
/// alone; anything without a leading number gives 0.
NSInteger SLParseNumberPair(NSString *text, NSInteger *count);

/// The year of "1999", "1999-05-01" or "1999-05-01T10:00:00", 0 if none.
NSInteger SLParseYear(NSString *text);

/// Fills the track's fields from a file's tags, keyed as FFmpeg names
/// them (lowercase: "title", "track", "album_artist"...).  Fields the tags
/// say nothing about keep their value.
void SLTrackApplyTags(SLTrack *track, NSDictionary *tags);

/// "MPEG audio file", "FLAC audio file"... for the file's extension.
NSString *SLKindForPath(NSString *path);

/// The extensions (lowercase) of the audio files a folder import takes.
NSSet *SLAudioFileExtensions(void);

#endif /* SLTagMapping_h */
