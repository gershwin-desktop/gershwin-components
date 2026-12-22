/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLImporter_h
#define PLImporter_h

#import <Foundation/Foundation.h>

@class PLImporter;
@class PLPhoto;
@class PLLibraryFolder;

@protocol PLImporterDelegate <NSObject>
/// DONE of TOTAL files are read; on the main thread.
- (void)importer:(PLImporter *)importer didImport:(NSUInteger)done of:(NSUInteger)total;
/// The import is over: PHOTOS are new (without IDs yet), SKIPPED were in
/// the library already, FAILED could not be read or copied.
- (void)importer:(PLImporter *)importer didFinishWithPhotos:(NSArray *)photos skipped:(NSUInteger)skipped
          failed:(NSArray *)failed;
@end

/**
 * Brings picture files into the library on a thread of its own: each is
 * read for its size and EXIF details and copied into the library folder
 * (or left where it is, when the person prefers that).  A file already
 * in the library (same name, size and date taken) is skipped.
 */
@interface PLImporter : NSObject

@property (nonatomic, weak) id<PLImporterDelegate> delegate;
/// Copy into the library folder rather than refer to the files where
/// they are.
@property (nonatomic, assign) BOOL copiesFiles;
/// Reads each copy back and compares it with its original; a copy that
/// differs is removed from the library and the original left alone.
@property (nonatomic, assign) BOOL verifiesCopies;
/// Of the last import's failed files, those whose copy did not match.
@property (nonatomic, readonly, copy) NSArray *unverifiedPaths;
@property (nonatomic, readonly) BOOL importing;

- (instancetype)initWithFolder:(PLLibraryFolder *)folder;

/// Imports the pictures at PATHS (files and folders).  KNOWN holds the
/// duplicate keys of the photos in the library.  NO while another
/// import runs.
- (BOOL)importPaths:(NSArray *)paths known:(NSSet *)known;
- (void)cancel;

/// What makes two photos the same picture for importing.
+ (NSString *)duplicateKeyOfPhoto:(PLPhoto *)photo;

@end

#endif /* PLImporter_h */
