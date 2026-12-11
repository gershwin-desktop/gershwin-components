/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLOrganizer_h
#define SLOrganizer_h

#import <Foundation/Foundation.h>

@class SLTrack;
@class SLLibrary;

/**
 * The managed music folder: where a song's file belongs in it (Artist/
 * Album/NN Name.ext, compilations under "Compilations"), which files are
 * out of place, and moving or copying them there.  Planning and the file
 * work are separate, so the copying of a whole library can run in the
 * background while the library itself changes only on the main thread.
 */

/// One file to move or copy into the music folder.
@interface SLFileMove : NSObject
@property (nonatomic, strong) SLTrack *track;
@property (nonatomic, copy) NSString *from;
@property (nonatomic, copy) NSString *to;
/// Copied (consolidating) rather than moved (keeping organized).
@property (nonatomic, assign) BOOL copies;
@end

/// A tag value made fit for a file or folder name.
NSString *SLSafeFileName(NSString *name, NSString *fallback);

/// Where a song's file belongs in the music folder.
NSString *SLOrganizedPath(SLTrack *track, NSString *folder, NSString *extension);

/// Whether a path lies inside a folder (not the folder itself).
BOOL SLPathIsInFolder(NSString *path, NSString *folder);

/// path, or "Name 1.ext", "Name 2.ext", ... if it is taken.
NSString *SLUniquePath(NSString *path, BOOL (^taken)(NSString *path));

/// The files to move so the songs inside the folder sit where they belong
/// (organize), and to copy so the songs outside it are in it too
/// (consolidate).  Songs whose files are missing are left alone.
NSArray *SLPlanFileMoves(NSArray *tracks, NSString *folder, BOOL organize, BOOL consolidate,
                         BOOL (^exists)(NSString *path));

/// Does the file work; safe on any thread.  Moved files leave no empty
/// folders behind inside the music folder (a picture of the album left
/// alone in one goes along).  Returns the moves that worked.
NSArray *SLPerformFileMoves(NSArray *moves, NSString *folder);

/// Points the songs at their new files; main thread.  Returns how many.
NSUInteger SLApplyFileMoves(SLLibrary *library, NSArray *done);

#endif /* SLOrganizer_h */
