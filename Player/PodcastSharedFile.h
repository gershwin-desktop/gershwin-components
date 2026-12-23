/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastSharedFile_h
#define PodcastSharedFile_h

#import <Foundation/Foundation.h>

/// The folder of the podcast files Player and SoundLibrary share
/// (subscriptions, episodes, Up Next): Application Support/Podcasts.
NSString *PodcastStorageDirectory(void);
/// Tests keep the files elsewhere; nil goes back to the folder above.
void PodcastSetStorageDirectory(NSString *directory);
NSString *PodcastStorageFile(NSString *name);
/// The shared file NAME (or folder), made from the program's own file
/// from before, OLDPATH, when there is none yet: a copy, so that an older
/// version of the program still finds its own.
NSString *PodcastStorageFileAdopting(NSString *name, NSString *oldPath);

/// What a program that saves leaves of the file as it is now: the keys
/// it changed since it read BASE (MINE) over what is there (THEIRS),
/// lists within lists merged the same way, so two programs saving at
/// once lose nothing but where both changed one key, and there the
/// saving program's wins.
id PodcastMergeChanges(id base, id mine, id theirs);

/**
 * A property list file more than one program reads and writes while
 * they run. It notices when another wrote it (-changedOnDisk), and a
 * save merges with what another wrote since this one read it, then
 * replaces the file atomically, so no reader sees half a file.
 */
@interface PodcastSharedFile : NSObject
{
@private
    NSString *_path;
    NSData *_base;                  // the file as last read or written here
    NSDictionary *_stamp;
    NSPropertyListFormat _format;
}

- (instancetype)initWithPath:(NSString *)path;

@property (nonatomic, readonly, copy) NSString *path;
/// How the file is written: XML unless set (binary for large lists).
@property (nonatomic, assign) NSPropertyListFormat format;

/// The file's property list (mutable, the caller's own), nil if there
/// is none or it is damaged.
- (id)read;
/// Writes MINE merged as above and returns what was written (to take in
/// as the program's own), nil if it could not be written.
- (id)save:(id)mine;
/// Another program wrote the file since this one last read or saved it.
- (BOOL)changedOnDisk;

@end

#endif /* PodcastSharedFile_h */
