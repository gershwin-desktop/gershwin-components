/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLLibrary_h
#define PLLibrary_h

#import <Foundation/Foundation.h>
#import "PLPhoto.h"
#import "PLEventGrouping.h"

@class PLEdits;
@class PLSmartRules;

/// Posted after every change, on the thread that made it.
extern NSString *const PLLibraryDidChangeNotification;

/**
 * What changed in the library since the changes were last taken, as
 * copies, so another thread can write them while the library goes on
 * changing.
 */
@interface PLLibraryChanges : NSObject
/// PLPhoto copies: new ones, and ones whose values changed.
@property (nonatomic, readonly) NSArray *insertedPhotos;
@property (nonatomic, readonly) NSArray *updatedPhotos;
/// Photo IDs (NSNumber) whose keywords are to be written, with the rest
/// of the photo or alone.
@property (nonatomic, readonly) NSSet *keywordPhotoIDs;
@property (nonatomic, readonly) NSSet *deletedPhotoIDs;
/// PLEvent and PLAlbum copies to write.
@property (nonatomic, readonly) NSArray *events;
@property (nonatomic, readonly) NSSet *deletedEventIDs;
@property (nonatomic, readonly) NSArray *albums;
/// Album IDs whose photos changed (their order included).
@property (nonatomic, readonly) NSSet *albumMemberIDs;
@property (nonatomic, readonly) NSSet *deletedAlbumIDs;
/// The library's own values: key -> NSString or NSNumber.
@property (nonatomic, readonly) NSDictionary *values;
- (BOOL)isEmpty;
@end

/**
 * The photo library in memory: photos, events, albums and the Trash.
 * Changes go through these methods, which remember what changed so it
 * can be written a little at a time.  Use it from one thread (the main
 * thread in the program).
 */
@interface PLLibrary : NSObject

/// An empty library.
- (instancetype)init;
/// A library as read from its store: nothing has changed yet.
- (instancetype)initWithPhotos:(NSArray *)photos events:(NSArray *)events albums:(NSArray *)albums
                        values:(NSDictionary *)values;

/// The import the last photos came in with.
@property (nonatomic, readonly) int64_t lastImportID;

#pragma mark Reading

- (PLPhoto *)photoWithID:(int64_t)photoID;
- (PLEvent *)eventWithID:(int64_t)eventID;
- (PLAlbum *)albumWithID:(int64_t)albumID;
/// Every photo, the Trash included.
- (NSArray *)allPhotos;
/// The photos not in the Trash, by the date they were taken.
- (NSArray *)photos;
/// In the order they were put there, the latest first.
- (NSArray *)trashedPhotos;
/// Events with photos outside the Trash, the earliest first.
- (NSArray *)events;
/// The photos of an event outside the Trash, by date taken.
- (NSArray *)photosInEvent:(PLEvent *)event;
/// The photo shown for an event: its key photo, else its first.
- (PLPhoto *)keyPhotoOfEvent:(PLEvent *)event;
/// When the first and last photos of the event were taken.
- (NSDate *)startOfEvent:(PLEvent *)event;
- (NSDate *)endOfEvent:(PLEvent *)event;
- (NSString *)eventNameOfPhoto:(PLPhoto *)photo;
/// Albums, folders and smart albums inside FOLDERID (0 for the top), in
/// their order.
- (NSArray *)albumsInFolder:(int64_t)folderID;
- (NSArray *)allAlbums;
/// A plain album's photos in its order, a smart album's by date; the
/// Trash left out.  NOW is when "in the last" rules count back from.
- (NSArray *)photosInAlbum:(PLAlbum *)album now:(NSDate *)now;
/// The photos of the last import, by date taken.
- (NSArray *)lastImportPhotos;
/// Photos taken on or after DATE.
- (NSArray *)photosTakenSince:(NSDate *)date;
/// Every keyword used, sorted.
- (NSArray *)allKeywords;

#pragma mark Changing

/// Adds PHOTOS (filled in but without IDs) as one import made at DATE:
/// they get IDs and are grouped into new events as SPLIT says.
/// Returns the new events.
- (NSArray *)importPhotos:(NSArray *)photos date:(NSDate *)date split:(PLEventSplit)split;
/// Something about PHOTO changed (title, description, date, ...).
- (void)photoDidChange:(PLPhoto *)photo;
- (void)setRating:(NSInteger)rating ofPhotos:(NSArray *)photos;
- (void)setKeywords:(NSArray *)keywords ofPhoto:(PLPhoto *)photo;
/// Adds KEYWORD to each of PHOTOS (or takes it away).
- (void)addKeyword:(NSString *)keyword toPhotos:(NSArray *)photos;
- (void)removeKeyword:(NSString *)keyword fromPhotos:(NSArray *)photos;
- (void)setEdits:(PLEdits *)edits ofPhoto:(PLPhoto *)photo;
- (void)moveToTrash:(NSArray *)photos;
- (void)putBackFromTrash:(NSArray *)photos;
/// Takes PHOTOS out of the library for good, from albums and events.
- (void)removePhotos:(NSArray *)photos;

- (void)renameEvent:(PLEvent *)event to:(NSString *)name;
- (void)setKeyPhoto:(PLPhoto *)photo ofEvent:(PLEvent *)event;
/// Moves the photos of the other events into the first one.
- (void)mergeEvents:(NSArray *)events;

- (PLAlbum *)addAlbumNamed:(NSString *)name kind:(PLAlbumKind)kind inFolder:(int64_t)folderID;
- (void)renameAlbum:(PLAlbum *)album to:(NSString *)name;
/// A folder goes with what is in it.
- (void)deleteAlbum:(PLAlbum *)album;
/// Adds those not in it yet, at its end.
- (void)addPhotos:(NSArray *)photos toAlbum:(PLAlbum *)album;
- (void)removePhotos:(NSArray *)photos fromAlbum:(PLAlbum *)album;
- (void)setRules:(PLSmartRules *)rules ofAlbum:(PLAlbum *)album;

#pragma mark Storing

/// What changed since the last call, nil when nothing did.
- (PLLibraryChanges *)takeChanges;
/// Writing CHANGES failed: they and everything else are written again
/// with the next changes.
- (void)takeBackChanges:(PLLibraryChanges *)changes;

@end

#endif /* PLLibrary_h */
