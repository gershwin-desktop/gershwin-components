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

/// The tags to write into a song's file, keyed as FFmpeg names them; an
/// empty value means the file should not have that tag.
NSDictionary *SLTagsForTrack(SLTrack *track);

/// The tags of after (from SLTagsForTrack) that differ from before: what
/// an edit changed, so a file is given only those and keeps the rest as
/// it wrote them (a full date, say, where the library knows the year).
NSDictionary *SLTagChanges(NSDictionary *before, NSDictionary *after);

/// A file's tags with the new ones put in: every other name the file may
/// use for the same field (any case) goes, the new value comes in, and
/// tags this program knows nothing of stay.
NSDictionary *SLMergeTags(NSDictionary *existing, NSDictionary *changes);

/// "MPEG audio file", "FLAC audio file"... for the file's extension.
NSString *SLKindForPath(NSString *path);

/// The extensions (lowercase) of the audio files a folder import takes.
NSSet *SLAudioFileExtensions(void);

#endif /* SLTagMapping_h */
