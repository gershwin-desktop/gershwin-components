/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLExporter_h
#define PLExporter_h

#import <Foundation/Foundation.h>

@class PLLibraryFolder;

/// How photos are written out.
@interface PLExportOptions : NSObject
/// PNG rather than JPEG.
@property (nonatomic, assign) BOOL png;
/// The longer side at most; 0 keeps the full size.
@property (nonatomic, assign) NSUInteger maxSide;
/// Files named after the photos' titles rather than their file names.
@property (nonatomic, assign) BOOL namesFromTitles;
/// JPEG quality, 0 to 1.
@property (nonatomic, assign) double quality;
@end

/**
 * Writes photos, with their edits, as new files into a folder, on a
 * thread of its own.  Names already taken get a number.
 */
@interface PLExporter : NSObject

/// The file name (without extension) PHOTO is exported under.
+ (NSString *)baseNameForTitle:(NSString *)title originalName:(NSString *)originalName
                    fromTitles:(BOOL)fromTitles;

- (instancetype)initWithFolder:(PLLibraryFolder *)folder;
/// PROGRESS (done, total) and COMPLETION (written, failed names) run on
/// the main thread.
- (void)exportPhotos:(NSArray *)photos toDirectory:(NSString *)directory options:(PLExportOptions *)options
            progress:(void (^)(NSUInteger done, NSUInteger total))progress
          completion:(void (^)(NSUInteger written, NSArray *failed))completion;

@end

#endif /* PLExporter_h */
