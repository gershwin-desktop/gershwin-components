/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLTagWriter_h
#define SLTagWriter_h

#import <Foundation/Foundation.h>

/**
 * Writes tags into song files without touching the sound: FFmpeg copies
 * every stream into a new file next to the old one with the new tags,
 * the copy is checked (the same sound packets, byte for byte, and the
 * same pictures), and only then does it replace the file.  MP3, MPEG-4
 * audio (.m4a, .m4b), FLAC, Ogg Vorbis and Opus files are written; any
 * other file is left as it is.
 */
@interface SLTagWriter : NSObject

/// Whether files of this kind (by extension) are written.
+ (BOOL)canWriteFile:(NSString *)path;

/// Puts the tags (keyed as FFmpeg names them; an empty value removes the
/// tag) into the file, keeping its other tags.  NO, with the reason, if
/// the file was left as it was.
+ (BOOL)writeTags:(NSDictionary *)tags toFile:(NSString *)path error:(NSError **)error;

/// The file's tags as FFmpeg reads them (the file's and the sound
/// stream's together), nil if it cannot be read.
+ (NSDictionary *)tagsOfFile:(NSString *)path;

@end

#endif /* SLTagWriter_h */
