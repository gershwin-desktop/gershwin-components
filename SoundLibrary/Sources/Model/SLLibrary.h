/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLibrary_h
#define SLLibrary_h

#import <Foundation/Foundation.h>

@class SLTrack;
@class SLPlaylist;
@class SLSmartRules;

/// Posted on the main thread after the library changed; the object is the
/// library.
extern NSString *const SLLibraryDidChangeNotification;

/**
 * All songs and playlists of one library, with the rules that keep them
 * consistent: IDs are unique, a location is in the library once, removing
 * a song removes it from every playlist, live smart playlists follow
 * every change.  Foundation only; SLLibraryFormat reads and writes it.
 */
@interface SLLibrary : NSObject

@property (nonatomic, copy) NSString *libraryPersistentID;
/// file:// URL of the folder imported files are copied into.
@property (nonatomic, copy) NSString *musicFolder;
/// Top-level keys of the library file this program has no use for.
@property (nonatomic, strong) NSMutableDictionary *extraProperties;
/// Playlists of the file this program does not show (another program's
/// built-in lists), kept as they were read.
@property (nonatomic, strong) NSMutableArray *preservedPlaylists;
/// Bumped by every change; the window and the saving timer watch it.
@property (nonatomic, readonly) NSUInteger changeCount;

/// Every track, in the order they were added.
- (NSArray *)tracks;
- (NSUInteger)count;
- (SLTrack *)trackWithID:(NSInteger)trackID;
- (SLTrack *)trackWithLocation:(NSString *)location;
- (SLTrack *)trackWithPersistentID:(NSString *)persistentID;
/// Songs, not podcast episodes.
- (NSArray *)musicTracks;
- (NSArray *)podcastTracks;

/// Gives the track an ID (keeping its own if free), a persistent ID and
/// the date it was added, unless it has them.  Returns the track already
/// there for the location instead, if there is one.
- (SLTrack *)addTrack:(SLTrack *)track;
- (void)removeTracks:(NSArray *)tracks;
/// The song's file is elsewhere now (found again, or moved by the
/// library); NO if another song has that location already.
- (BOOL)setLocation:(NSString *)location ofTrack:(SLTrack *)track;
/// The songs marked missing whose files were under oldFolder are looked
/// for at the same place under newFolder, as when a whole folder moved;
/// those found there get their new location.  Returns them.
- (NSArray *)relocateMissingTracksFrom:(NSString *)oldFolder to:(NSString *)newFolder
                                exists:(BOOL (^)(NSString *path))exists;
/// Removes the songs and returns what -restoreRemovedTracks: needs to
/// put them back where they were, in the playlists too (for undo).
- (id)removeTracksRemembering:(NSArray *)tracks;
- (void)restoreRemovedTracks:(id)removed;

- (NSArray *)playlists;
- (SLPlaylist *)playlistWithID:(NSInteger)playlistID;
- (SLPlaylist *)playlistWithPersistentID:(NSString *)persistentID;
/// Adds a playlist read from a file or made by the user, giving it IDs.
- (void)addPlaylist:(SLPlaylist *)playlist;
- (SLPlaylist *)addPlaylistNamed:(NSString *)name smartRules:(SLSmartRules *)rules;
- (void)removePlaylist:(SLPlaylist *)playlist;
/// Puts a playlist back where it was, with its IDs (for undo).
- (void)insertPlaylist:(SLPlaylist *)playlist atIndex:(NSUInteger)index;
- (NSUInteger)indexOfPlaylist:(SLPlaylist *)playlist;
/// Gives a plain playlist these songs, in this order (for undo).
- (void)setTrackIDs:(NSArray *)trackIDs ofPlaylist:(SLPlaylist *)playlist;
- (void)renamePlaylist:(SLPlaylist *)playlist to:(NSString *)name;
/// The rules changed: the playlist is worked out again.
- (void)setSmartRules:(SLSmartRules *)rules ofPlaylist:(SLPlaylist *)playlist;
/// A new, empty folder at the top.
- (SLPlaylist *)addFolderNamed:(NSString *)name;
/// The folder a playlist is in, nil at the top (or if its folder is gone).
- (SLPlaylist *)parentOfPlaylist:(SLPlaylist *)playlist;
/// The playlists in a folder, nil for those at the top, in library order.
- (NSArray *)childrenOfPlaylist:(SLPlaylist *)folder;
/// Everything inside a folder, at any depth, the deepest first.
- (NSArray *)descendantsOfPlaylist:(SLPlaylist *)folder;
/// Puts a playlist into a folder (nil: at the top).  NO for something
/// that is not a folder, or a folder into itself or one inside it.
- (BOOL)movePlaylist:(SLPlaylist *)playlist intoFolder:(SLPlaylist *)folder;
/// "untitled playlist", "untitled playlist 2"...
- (NSString *)uniquePlaylistName:(NSString *)base;

/// The songs of a playlist, in its order (a smart one's worked out; a
/// folder's are those of the playlists in it, each once).
- (NSArray *)tracksOfPlaylist:(SLPlaylist *)playlist;
/// Adds the songs at the index (NSNotFound: at the end).
- (void)addTracks:(NSArray *)tracks toPlaylist:(SLPlaylist *)playlist atIndex:(NSUInteger)index;
- (void)removeRows:(NSIndexSet *)rows fromPlaylist:(SLPlaylist *)playlist;
/// Moves the rows so that they start where index was before the move.
- (void)moveRows:(NSIndexSet *)rows inPlaylist:(SLPlaylist *)playlist toIndex:(NSUInteger)index;

/// A song played to its end: one more play, played now.
- (void)noteTrackPlayed:(SLTrack *)track at:(NSDate *)date;
/// The song was passed over after a moment's listening.
- (void)noteTrackSkipped:(SLTrack *)track at:(NSDate *)date;
/// Tags, ratings or the like of these tracks changed.
- (void)tracksDidChange:(NSArray *)tracks;
/// Works out the live smart playlists again.
- (void)refreshSmartPlaylists;

/// Batches changes: one notification at the end.
- (void)beginChanges;
- (void)endChanges;

/// The next free IDs, for the file format.
- (NSInteger)nextTrackID;

@end

/// The folders a file moved between, from where it was and where it was
/// found: the parts of the paths that differ before the trailing folders
/// they share (/old/Music/Band/a.mp3 and /disk/Band/a.mp3 give /old/Music
/// and /disk).  With different file names, the files' own folders.
void SLFoldersOfMove(NSString *oldPath, NSString *newPath,
                     NSString **oldFolder, NSString **newFolder);

#endif /* SLLibrary_h */
