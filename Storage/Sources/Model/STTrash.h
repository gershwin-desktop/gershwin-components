/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Moving things to the desktop's trash, the ~/.Trash folder the file
 * manager shows as the Trash.  Taken names get "_copy", "_copy2", ...
 * before the extension, as the file manager names them, so the trash
 * looks the same whichever program filled it.  Nothing is ever deleted.
 */

#import <Foundation/Foundation.h>

/// ~/.Trash
NSString *STTrashFolder(void);

/// The name a file gets in the trash, given which names are taken there.
NSString *STTrashNameFor(NSString *name, BOOL (^taken)(NSString *name));

/// Whether anything (a link too) is at the raw path.
BOOL STPathExists(NSData *pathBytes);

/// Whether the file or folder at the raw path is the Trash folder or in it.
BOOL STIsInTrash(NSData *pathBytes, NSString *trashFolder);

/// Moves the item at the raw path bytes into the trash folder (made when
/// missing).  Returns YES when it moved; otherwise *reason (if given) says
/// why in plain words.  What is in the Trash already never moves.
BOOL STMoveToTrash(NSData *pathBytes, NSString *trashFolder, NSString **reason);
