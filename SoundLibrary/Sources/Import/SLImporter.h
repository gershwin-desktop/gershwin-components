/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLImporter_h
#define SLImporter_h

#import <Foundation/Foundation.h>

@class SLLibrary;
@class SLPlaylist;
@class SLImporter;
@class SLTrack;

@protocol SLImporterDelegate <NSObject>
@optional
/// Progress, on the main thread: done of total files looked at.
- (void)importer:(SLImporter *)importer didProgress:(NSUInteger)done of:(NSUInteger)total;
/// Songs went into the library.  artwork: persistent ID -> picture data.
- (void)importer:(SLImporter *)importer didAddTracks:(NSArray *)tracks
         artwork:(NSDictionary *)artwork;
/// The last job ended; failures lists the files that could not be read.
- (void)importerDidFinish:(SLImporter *)importer failures:(NSArray *)failures;
@end

/**
 * Adds files and folders to the library: walks the folders, reads each
 * new file's tags and picture with FFmpeg (Player's media info) on a
 * thread of its own, and hands the songs to the library on the main
 * thread in batches, so a large folder neither blocks the window nor
 * floods it with changes.
 */
@interface SLImporter : NSObject

@property (nonatomic, weak) id<SLImporterDelegate> delegate;
@property (nonatomic, readonly, getter=isBusy) BOOL busy;
/// Copy each file into this folder (Artist/Album/NN Name.ext) before it
/// is added; nil leaves the files where they are.
@property (nonatomic, copy) NSString *managedFolder;

- (instancetype)initWithLibrary:(SLLibrary *)library;

/// Files and folders, in the background; the new songs also go into the
/// playlist, when given, at the end.
- (void)addPaths:(NSArray *)paths toPlaylist:(SLPlaylist *)playlist;

/// A song made from a file's tags, without adding it anywhere (also for
/// reading a file again after its tags changed).  nil if FFmpeg cannot
/// read the file.  artwork receives the picture data, if any.
+ (SLTrack *)trackForFile:(NSString *)path artwork:(NSData **)artwork;

/// The picture next to a file (cover.jpg, folder.png and the like), else nil.
+ (NSData *)folderArtworkForFile:(NSString *)path;

/// Where a file goes in a managed music folder.
+ (NSString *)destinationForTrack:(SLTrack *)track inFolder:(NSString *)folder
                        extension:(NSString *)extension;

@end

#endif /* SLImporter_h */
