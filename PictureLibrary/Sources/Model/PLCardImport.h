/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLCardImport_h
#define PLCardImport_h

#import <Foundation/Foundation.h>

/// A file on a card: a photo, or a video the library does not take.
@interface PLCardItem : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) BOOL video;
@property (nonatomic, assign) long long fileSize;
/// When the camera took it (from the file's header, else its date).
@property (nonatomic, strong) NSDate *date;
/// The photo is in the library already.
@property (nonatomic, assign) BOOL inLibrary;
/// From the photo's header, for drawing it: its size upright (0 when the
/// header did not say) and its EXIF orientation.
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
@property (nonatomic, assign) NSInteger orientation;
- (NSString *)name;
/// The photo's header could not be read (an empty or damaged file), so
/// it would only fail to import.
@property (nonatomic, assign) BOOL unreadable;
/// A photo not in the library yet.
- (BOOL)isNew;
@end

/**
 * What is on a card and what of it the library has: the rules of the
 * import view, without the view.
 */
@interface PLCardContents : NSObject

+ (BOOL)isVideoFile:(NSString *)path;

/// The photos and videos in the folders of DCIM, hidden ones left out,
/// in name order folder by folder.
+ (NSArray *)itemsInFolder:(NSString *)dcim;

/// Reads each photo's header for its date and marks those whose
/// duplicate key (as PLPhoto makes it) is in KNOWN.  Reads the card, so
/// it is called off the main thread.
+ (void)markItems:(NSArray *)items known:(NSSet *)known;

/// The items chosen when a card is shown, and by Import All New: the
/// photos not in the library yet.
+ (NSIndexSet *)newIndexesOfItems:(NSArray *)items;

/// The files the importer is given for the items at CHOSEN: photos only.
+ (NSArray *)pathsOfItems:(NSArray *)items atIndexes:(NSIndexSet *)chosen;

/// The videos an import leaves on the card, for the notice: those at
/// CHOSEN, or with nil (Import All New) every video on the card.
+ (NSUInteger)videosLeftOfItems:(NSArray *)items atIndexes:(NSIndexSet *)chosen;

/// What the event name field holds after an import of IMPORTED photos
/// named NAME: empty once photos came in, so the next import does not
/// make a second event of the same name; kept when nothing came in, to
/// try again.
+ (NSString *)eventNameAfterImport:(NSString *)name imported:(NSUInteger)imported;

/// The bottom bar's line for a card: how much is on it, how much is new
/// and how much is chosen.
+ (NSString *)statusLineForItems:(NSArray *)items selected:(NSUInteger)selected;

@end

typedef NS_ENUM(NSInteger, PLCopyOutcome) {
    PLCopyDone,
    /// The original could not be read or the copy not written.
    PLCopyFailed,
    /// The copy read back differs from the original.
    PLCopyDidNotMatch
};

/**
 * Checks a copy against its original, read back from the disk: the same
 * size, and the same checksum (64 bit FNV-1a over every byte).
 */
@interface PLCopyCheck : NSObject
/// NO when the file cannot be read.
+ (BOOL)checksumOfFile:(NSString *)path into:(uint64_t *)sum;
+ (BOOL)copyAtPath:(NSString *)copy matchesOriginal:(NSString *)original;
/// Copies SOURCE to TARGET, a file that must not exist yet, keeping its
/// date, and with VERIFY reads the copy back.  On any failure nothing is
/// left at TARGET, so a card taken out halfway leaves no partial file.
+ (PLCopyOutcome)copyFileAtPath:(NSString *)source toPath:(NSString *)target verify:(BOOL)verify;
@end

/// What an import from a card came to, said in a notice.
@interface PLCardImportResult : NSObject
@property (nonatomic, assign) NSUInteger imported;
/// In the library already.
@property (nonatomic, assign) NSUInteger skipped;
/// Files that could not be read or copied.
@property (nonatomic, copy) NSArray *failed;
/// Files whose copy did not match the card; the copy was taken back.
@property (nonatomic, copy) NSArray *unverified;
/// Videos chosen, which stay on the card.
@property (nonatomic, assign) NSUInteger videos;
- (NSString *)title;
- (NSString *)message;
@end

#endif /* PLCardImport_h */
