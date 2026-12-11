/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLFileIdentity_h
#define SLFileIdentity_h

#import <Foundation/Foundation.h>

@class SLTrack;

/**
 * A file as the search for moved files sees it: where it is, which file
 * it is (device and inode), its size and modification time, and, once
 * read, what its tags say.  Plain values, so the matching is tested with
 * made-up records.
 */
@interface SLFileRecord : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) unsigned long long device;
@property (nonatomic, assign) unsigned long long inode;
/// Bytes.
@property (nonatomic, assign) long long size;
/// Seconds since the reference date.
@property (nonatomic, assign) NSTimeInterval modified;
/// The values below hold what the tags say.
@property (nonatomic, assign) BOOL tagsRead;
/// Milliseconds.
@property (nonatomic, assign) NSInteger duration;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;

/// The file at the path as it is now; nil if there is no regular file.
+ (instancetype)recordOfFileAtPath:(NSString *)path;
/// The song's file as the library last saw it.
+ (instancetype)recordOfTrack:(SLTrack *)track;
@end

/// The song takes the identity of the file (device, inode, size, time);
/// YES if any of it was new, so the song is written to the database.
BOOL SLTrackTakeFileIdentity(SLTrack *track, SLFileRecord *file);

/// The file a song's file moved to, among files found near where it was:
/// the one with the same inode on the same device (moved or renamed,
/// still the same file), else the one of the same size whose duration
/// and tags are the song's (copied elsewhere and the old one deleted).
/// nil when no file or more than one could be it: then the listener is
/// asked.  readTags fills in the tags of a candidate when they are
/// needed (only files of the right size are read); it may be nil when
/// the candidates have their tags.
SLFileRecord *SLMatchMovedFile(SLFileRecord *wanted, NSArray *candidates,
                               void (^readTags)(SLFileRecord *candidate));

/// Where to look for a file that is not at its path any more: the
/// nearest folder above it that is still there, and the one above that
/// (a renamed album folder sits beside the old one).
NSArray *SLFoldersToSearchForMissingFile(NSString *path, BOOL (^exists)(NSString *folder));

/// The regular files in the folders and below them, folders first come
/// first, without hidden ones, symbolic links or the excluded paths.
/// Stops after limit entries and below maxDepth levels, so a search in a
/// large folder stays short.
NSArray *SLScanFolders(NSArray *folders, NSSet *excluded, NSUInteger limit, NSUInteger maxDepth);

#endif /* SLFileIdentity_h */
