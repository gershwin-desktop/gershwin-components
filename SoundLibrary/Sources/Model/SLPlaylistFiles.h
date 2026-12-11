/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPlaylistFiles_h
#define SLPlaylistFiles_h

#import <Foundation/Foundation.h>

/**
 * The plain playlist files other players read and write: M3U (with the
 * extended #EXTINF lines, in UTF-8) and PLS.  Entries are file paths or
 * web addresses.
 */

typedef NS_ENUM(NSInteger, SLPlaylistFileType) {
    SLPlaylistFileUnknown,
    SLPlaylistFileM3U,
    SLPlaylistFilePLS
};

/// By the file name's extension (.m3u, .m3u8, .pls).
SLPlaylistFileType SLPlaylistFileTypeForPath(NSString *path);

/// The text of a playlist file of these songs.  Songs without a file
/// (and no web address) are left out.
NSString *SLPlaylistFileText(NSArray *tracks, SLPlaylistFileType type);

/// The entries of a playlist file, in order: absolute paths for files
/// (relative ones resolved against the file's folder, file:// URLs
/// decoded), web addresses as they are.
NSArray *SLPlaylistFileEntries(NSString *text, SLPlaylistFileType type, NSString *folder);

/// Reads a playlist file as UTF-8, else Latin-1, which older M3U files use.
NSString *SLReadPlaylistFile(NSString *path);

#endif /* SLPlaylistFiles_h */
