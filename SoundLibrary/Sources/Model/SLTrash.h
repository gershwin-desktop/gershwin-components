/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLTrash_h
#define SLTrash_h

#import <Foundation/Foundation.h>

/**
 * Moving song files to the desktop's trash (~/.Trash) and back.  Names
 * that are taken in the trash get "_copy", "_copy2", ... before the
 * extension, as the file manager does, so the trash looks the same
 * whichever program filled it.
 */

/// ~/.Trash
NSString *SLTrashFolder(void);

/// The name a file gets in the trash, given which names are taken there.
NSString *SLTrashNameFor(NSString *name, BOOL (^taken)(NSString *name));

/// Moves the files into the trash folder (made if needed).  Returns the
/// original path to the path in the trash for every file that moved;
/// files that are gone or cannot move are left out.
NSDictionary *SLMoveFilesToTrash(NSArray *paths, NSString *trashFolder);

/// Moves files back from the trash, as SLMoveFilesToTrash returned them.
/// Returns the original paths that could not be put back.
NSArray *SLPutBackFromTrash(NSDictionary *moves);

#endif /* SLTrash_h */
