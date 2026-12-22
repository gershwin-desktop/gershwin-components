/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLPhoto_h
#define PLPhoto_h

#import <Foundation/Foundation.h>

@class PLEdits;
@class PLImageInfo;

/**
 * A photo in the library: where its original is, what the person said
 * about it (title, description, keywords, rating) and what its file
 * said (date taken, size, camera).  The original is never changed; the
 * edits are kept beside it.  Change photos through PLLibrary, which
 * remembers what to write.
 */
@interface PLPhoto : NSObject <NSCopying>

@property (nonatomic, assign) int64_t photoID;
/// Inside the library folder when the photo was copied there (relative
/// to it), anywhere else when it is referenced where it was (absolute).
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) BOOL referenced;
/// The file's name when it was imported.
@property (nonatomic, copy) NSString *originalName;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *photoDescription;
/// Sorted, each once.
@property (nonatomic, copy) NSArray *keywords;
/// 0 (none) to 5 stars.
@property (nonatomic, assign) NSInteger rating;
@property (nonatomic, strong) NSDate *dateTaken;
@property (nonatomic, strong) NSDate *dateImported;
@property (nonatomic, assign) int64_t importID;
@property (nonatomic, assign) int64_t eventID;
/// The original's size upright, in pixels.
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
@property (nonatomic, assign) long long fileSize;
/// "JPEG", "PNG", "GIF" or "TIFF".
@property (nonatomic, copy) NSString *format;
/// EXIF orientation of the original, 1 to 8.
@property (nonatomic, assign) NSInteger orientation;
@property (nonatomic, copy) NSString *cameraMake;
@property (nonatomic, copy) NSString *cameraModel;
/// Exposure time, f-number, sensitivity and focal length in a line.
@property (nonatomic, copy) NSString *exposure;
/// Never nil.
@property (nonatomic, strong) PLEdits *edits;
/// Counts the edits, so pictures made from an older edit are not used.
@property (nonatomic, assign) NSInteger editRevision;
/// In the Trash since TRASHEDDATE.
@property (nonatomic, assign) BOOL trashed;
@property (nonatomic, strong) NSDate *trashedDate;

/// The title, else the file's name without its extension.
- (NSString *)displayTitle;
/// "Make Model" as PLImageInfo makes it.
- (NSString *)cameraName;
/// The size of the photo as edited.
- (NSSize)editedSize;
/// Takes over what a file's header says: size, orientation, camera, and
/// the date taken when the camera had one.
- (void)takeInfo:(PLImageInfo *)info;
/// What makes two photos the same picture for importing: the file's
/// name, size and date taken.
- (NSString *)duplicateKey;

@end

/**
 * Photos grouped by when they were taken, as they came in one import.
 */
@interface PLEvent : NSObject <NSCopying>
@property (nonatomic, assign) int64_t eventID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) int64_t importID;
/// The photo shown for the event; 0 for its first.
@property (nonatomic, assign) int64_t keyPhotoID;
@end

typedef NS_ENUM(NSInteger, PLAlbumKind) {
    PLAlbumKindAlbum,
    /// Holds albums, not photos
    PLAlbumKindFolder,
    /// Photos chosen by rules
    PLAlbumKindSmart
};

@class PLSmartRules;

@interface PLAlbum : NSObject <NSCopying>
@property (nonatomic, assign) int64_t albumID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) PLAlbumKind kind;
/// The folder it is in; 0 at the top.
@property (nonatomic, assign) int64_t parentID;
@property (nonatomic, assign) NSInteger position;
/// Photo IDs (NSNumber) in the album's order; plain albums only.
@property (nonatomic, strong) NSMutableArray *photoIDs;
/// Smart albums only.
@property (nonatomic, strong) PLSmartRules *rules;
@end

#endif /* PLPhoto_h */
