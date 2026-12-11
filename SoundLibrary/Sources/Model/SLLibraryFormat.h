/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLibraryFormat_h
#define SLLibraryFormat_h

#import <Foundation/Foundation.h>

@class SLLibrary;
@class SLTrack;
@class SLPlaylist;

/// SoundLibrary's own keys in the file all start with this, so other
/// readers of the format pass over them.
extern NSString *const SLOwnKeyPrefix;

/// What an import did.
@interface SLImportReport : NSObject
@property (nonatomic, assign) NSUInteger tracksAdded;
/// Songs the library had already (same file); their plays and ratings
/// were merged.
@property (nonatomic, assign) NSUInteger tracksMerged;
@property (nonatomic, assign) NSUInteger playlistsAdded;
/// Locations (paths where known) of imported songs whose file is not
/// there.  They are imported all the same, so their plays and ratings
/// are kept for when the files come back.
@property (nonatomic, strong) NSMutableArray *missingFiles;
@end

/**
 * The library as an XML property list in the schema of the widely used
 * music library export of the mid 2000s: "Tracks" keyed by Track ID,
 * "Playlists" with "Playlist Items", ratings 0-100, locations as file://
 * URLs.  Keys it does not know are kept and written back; its own extra
 * data goes under keys that start with SLOwnKeyPrefix.
 */
@interface SLLibraryFormat : NSObject

/// The whole library as the property list to write.
+ (NSDictionary *)propertyListForLibrary:(SLLibrary *)library
                      applicationVersion:(NSString *)version
                                    date:(NSDate *)date;
/// A library as the property list holds it, IDs kept.  nil, with the
/// reason, for anything that is not such a library.
+ (SLLibrary *)libraryWithPropertyList:(id)plist error:(NSError **)error;

/// XML data, as written to disk.
+ (NSData *)dataForLibrary:(SLLibrary *)library applicationVersion:(NSString *)version;
+ (SLLibrary *)libraryWithData:(NSData *)data error:(NSError **)error;

/// One playlist as a file of its own: its songs and the playlist, which
/// "Import Library" (here or elsewhere) adds to a library.  A smart
/// playlist or a folder is written as the songs it holds now.
+ (NSData *)dataForPlaylist:(SLPlaylist *)playlist ofLibrary:(SLLibrary *)library
         applicationVersion:(NSString *)version;

/// Writes the file atomically; the file there before is kept next to it
/// as backupPath (when given).
+ (BOOL)writeLibrary:(SLLibrary *)library toPath:(NSString *)path
          backupPath:(NSString *)backupPath
  applicationVersion:(NSString *)version error:(NSError **)error;
+ (SLLibrary *)readLibraryAtPath:(NSString *)path error:(NSError **)error;

/// Merges another library's file into this one: songs by their file (the
/// location resolved to a local path), plays and ratings kept, user
/// playlists and smart playlists added.
+ (SLImportReport *)importLibraryAtPath:(NSString *)path into:(SLLibrary *)library
                                  error:(NSError **)error;
+ (SLImportReport *)importLibrary:(SLLibrary *)source into:(SLLibrary *)library;

+ (NSDictionary *)propertyListForTrack:(SLTrack *)track;
+ (SLTrack *)trackWithPropertyList:(NSDictionary *)plist;

/// The canonical file:// URL of a location from any writer
/// ("file://localhost/...", percent escapes), nil if not a file URL.
+ (NSString *)canonicalFileLocation:(NSString *)location;

@end

#endif /* SLLibraryFormat_h */
