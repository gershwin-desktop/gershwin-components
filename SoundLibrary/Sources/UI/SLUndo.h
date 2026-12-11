/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLUndo_h
#define SLUndo_h

#import <Foundation/Foundation.h>

@class SLLibrary;
@class SLPlaylist;

/**
 * Undo for changes to the library: one undo manager for the application,
 * which the main window hands out, and the registrations of the changes
 * it can take back.  Each takes back the change and registers the redo.
 */
NSUndoManager *SLUndoManager(void);

/// Call before changing these songs' values (Get Info, rating).
void SLUndoRegisterTrackEdit(SLLibrary *library, NSArray *tracks, NSString *actionName);
/// Call before changing a plain playlist's songs or name.
void SLUndoRegisterPlaylistChange(SLLibrary *library, SLPlaylist *playlist, NSString *actionName);
/// Call after -removeTracksRemembering:, with what it returned, and with
/// what SLMoveFilesToTrash returned if the files went to the trash (nil
/// otherwise): undo puts them back too.
void SLUndoRegisterRemoval(SLLibrary *library, id removed, NSDictionary *trashed, NSString *actionName);
/// Call before deleting a playlist.
void SLUndoRegisterPlaylistDeletion(SLLibrary *library, SLPlaylist *playlist);
/// Call before moving playlists into or out of folders.
void SLUndoRegisterPlaylistMoves(SLLibrary *library, NSArray *playlists);
/// Call after making a playlist.
void SLUndoRegisterPlaylistCreation(SLLibrary *library, SLPlaylist *playlist, NSString *actionName);

#endif /* SLUndo_h */
