/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLViewState_h
#define PLViewState_h

#import <Foundation/Foundation.h>

/// What the source list has chosen.
typedef NS_ENUM(NSInteger, PLSourceKind) {
    PLSourceEvents,
    PLSourcePhotos,
    PLSourceLastImport,
    PLSourceLastMonths,
    PLSourceAlbum,
    PLSourceSmartAlbum,
    PLSourceFolder,
    PLSourceTrash,
    /// A memory card or camera, to import from
    PLSourceDevice
};

/// Everything the window shows depends on.
@interface PLViewInputs : NSObject
@property (nonatomic, assign) PLSourceKind source;
@property (nonatomic, copy) NSString *sourceName;
/// The events source shows one event's photos rather than the events.
@property (nonatomic, copy) NSString *openEventName;
/// What is shown after the search: events in the events grid, photos
/// everywhere else.
@property (nonatomic, assign) NSUInteger itemCount;
/// The photos of what is shown, and their size on disk.
@property (nonatomic, assign) NSUInteger photoCount;
@property (nonatomic, assign) long long photoBytes;
/// Before the search.
@property (nonatomic, assign) NSUInteger sourceCount;
@property (nonatomic, assign) NSUInteger selectionCount;
@property (nonatomic, copy) NSString *searchText;
/// One photo is shown large.
@property (nonatomic, assign) BOOL viewing;
/// Which one, of how many (0 based).
@property (nonatomic, assign) NSUInteger viewerIndex;
/// It is being cropped.
@property (nonatomic, assign) BOOL cropping;
/// The photo shown large (or the one chosen) has edits.
@property (nonatomic, assign) BOOL photoEdited;
/// An import runs: DONE of TOTAL files.
@property (nonatomic, assign) BOOL importing;
@property (nonatomic, assign) NSUInteger importDone;
@property (nonatomic, assign) NSUInteger importTotal;
@end

/// What the window shows: worked out here so the tests can check it
/// without a window.
@interface PLViewState : NSObject
+ (instancetype)stateWithInputs:(PLViewInputs *)inputs;

/// The events, each one picture, rather than photos.
@property (nonatomic, readonly) BOOL showsEvents;
/// The bar above the photos of an open event, with the way back.
@property (nonatomic, readonly) BOOL showsEventHeader;
@property (nonatomic, readonly, copy) NSString *eventHeaderTitle;
@property (nonatomic, readonly, copy) NSString *statusLine;
/// Shown in place of the grid when it is empty.
@property (nonatomic, readonly, copy) NSString *emptyMessage;
@property (nonatomic, readonly, copy) NSString *searchPlaceholder;
@property (nonatomic, readonly) BOOL sizeSliderEnabled;
@property (nonatomic, readonly) BOOL searchEnabled;

/// What can be done to the photos chosen (or the one shown).
@property (nonatomic, readonly) BOOL hasPhotoTarget;
@property (nonatomic, readonly) BOOL infoEnabled;
@property (nonatomic, readonly) BOOL rotateEnabled;
@property (nonatomic, readonly) BOOL editEnabled;
@property (nonatomic, readonly) BOOL exportEnabled;
@property (nonatomic, readonly) BOOL ratingEnabled;
@property (nonatomic, readonly) BOOL slideshowEnabled;
@property (nonatomic, readonly) BOOL deleteEnabled;
/// "Move to Trash", "Remove from Album", "Delete Permanently".
@property (nonatomic, readonly, copy) NSString *deleteTitle;
@property (nonatomic, readonly) BOOL putBackEnabled;
@property (nonatomic, readonly) BOOL showsEmptyTrash;
@property (nonatomic, readonly) BOOL emptyTrashEnabled;
@property (nonatomic, readonly) BOOL revertEnabled;
@property (nonatomic, readonly) BOOL newAlbumFromSelectionEnabled;

/// The large view
@property (nonatomic, readonly, copy) NSString *viewerTitle;
@property (nonatomic, readonly) BOOL previousEnabled;
@property (nonatomic, readonly) BOOL nextEnabled;
/// Rotating, straightening and adjusting wait while a crop is drawn.
@property (nonatomic, readonly) BOOL editToolsEnabled;
@end

#endif /* PLViewState_h */
