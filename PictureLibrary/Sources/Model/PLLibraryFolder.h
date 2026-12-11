/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLLibraryFolder_h
#define PLLibraryFolder_h

#import <Foundation/Foundation.h>

@class PLPhoto;

/**
 * Where the library keeps its files: the database, the originals copied
 * in (by the day they were imported), and the thumbnails made of them.
 */
@interface PLLibraryFolder : NSObject

/// ~/Pictures/PictureLibrary unless the defaults name another folder.
+ (NSString *)defaultPath;

- (instancetype)initWithPath:(NSString *)path;
@property (nonatomic, readonly) NSString *path;
- (NSString *)databasePath;
- (NSString *)originalsPath;
- (NSString *)thumbnailsPath;

/// The original's file, wherever it is.
- (NSString *)fileOfPhoto:(PLPhoto *)photo;
/// The thumbnail of the photo as it is edited now.
- (NSString *)thumbnailOfPhoto:(PLPhoto *)photo;
/// Every thumbnail made of the photo, also for its older edits.
- (NSArray *)thumbnailsOfPhotoID:(int64_t)photoID;

/// Where a file named NAME is copied when imported on DATE: in a folder
/// for that day, with a number added when the name is taken.  Relative
/// to the library folder.
- (NSString *)relativePathForImportOf:(NSString *)name date:(NSDate *)date;

/// SOURCE is a picture this program reads: JPEG, PNG, TIFF or GIF, by
/// its extension.
+ (BOOL)isPictureFile:(NSString *)path;
/// The picture files at PATHS, folders searched through, each once, in
/// a stable order.
+ (NSArray *)pictureFilesAtPaths:(NSArray *)paths;

@end

#endif /* PLLibraryFolder_h */
