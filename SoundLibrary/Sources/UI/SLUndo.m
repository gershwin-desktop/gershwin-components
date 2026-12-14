/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLUndo.h"
#import "SLLibrary.h"
#import "SLPlaylist.h"
#import "SLTrack.h"
#import "SLTrash.h"
#import "SLTagSync.h"

NSUndoManager *SLUndoManager(void)
{
    static NSUndoManager *manager;
    if (manager == nil) {
        manager = [[NSUndoManager alloc] init];
        // Plenty for a session, and the snapshots stay bounded
        [manager setLevelsOfUndo:50];
    }
    return manager;
}

/// Carries out undo and redo: the undo manager keeps it and the
/// arguments alive as long as it needs them.
@interface SLUndoActions : NSObject
@end

@implementation SLUndoActions

+ (SLUndoActions *)shared
{
    static SLUndoActions *shared;
    if (shared == nil) {
        shared = [[SLUndoActions alloc] init];
    }
    return shared;
}

static NSArray *snapshotsOf(NSArray *tracks)
{
    NSMutableArray *pairs = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (SLTrack *t in tracks) {
        [pairs addObject:@[t, [t copy]]];
    }
    return pairs;
}

- (void)restoreTracks:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    NSArray *pairs = args[@"pairs"];
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSArray *pair in pairs) {
        [tracks addObject:pair[0]];
    }
    [[SLUndoManager() prepareWithInvocationTarget:self]
        restoreTracks:@{@"library": library, @"pairs": snapshotsOf(tracks)}];
    SLTagSyncNoteEdit(tracks);
    // The file stays where it is now: it may have been moved since (the
    // music folder kept organized moves it back), and the library knows
    // songs by their files
    for (NSArray *pair in pairs) {
        SLTrack *t = pair[0];
        NSString *location = t.location;
        [t takeValuesOfTrack:pair[1]];
        t.location = location;
    }
    [library tracksDidChange:tracks];
}

static NSDictionary *playlistSnapshot(SLLibrary *library, SLPlaylist *p)
{
    return @{@"library": library, @"playlist": p, @"trackIDs": [p.trackIDs copy] ?: @[],
             @"name": p.name ?: @""};
}

- (void)restorePlaylist:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    SLPlaylist *p = args[@"playlist"];
    [[SLUndoManager() prepareWithInvocationTarget:self] restorePlaylist:playlistSnapshot(library, p)];
    [library beginChanges];
    [library renamePlaylist:p to:args[@"name"]];
    [library setTrackIDs:args[@"trackIDs"] ofPlaylist:p];
    [library endChanges];
}

- (void)restoreRemoved:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    id removed = args[@"removed"];
    NSDictionary *moves = args[@"moves"];
    // The files come back with the songs, or the songs would be missing
    if (moves != nil) {
        SLPutBackFromTrash(moves);
    }
    [[SLUndoManager() prepareWithInvocationTarget:self]
        removeAgain:@{@"library": library, @"tracks": removed[@"tracks"], @"trash": @(moves != nil)}];
    [library restoreRemovedTracks:removed];
}

- (void)removeAgain:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    NSArray *tracks = args[@"tracks"];
    NSMutableDictionary *next = [NSMutableDictionary dictionary];
    if ([args[@"trash"] boolValue]) {
        NSMutableArray *paths = [NSMutableArray array];
        for (SLTrack *t in tracks) {
            if ([t path] != nil) {
                [paths addObject:[t path]];
            }
        }
        next[@"moves"] = SLMoveFilesToTrash(paths, SLTrashFolder());
    }
    id removed = [library removeTracksRemembering:tracks];
    next[@"library"] = library;
    next[@"removed"] = removed;
    [[SLUndoManager() prepareWithInvocationTarget:self] restoreRemoved:next];
}

- (void)restoreFolders:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    NSMutableArray *now = [NSMutableArray array];
    for (NSArray *place in args[@"places"]) {
        SLPlaylist *p = place[0];
        [now addObject:@[p, p.parentPersistentID ?: @""]];
    }
    [[SLUndoManager() prepareWithInvocationTarget:self] restoreFolders:@{@"library": library, @"places": now}];
    [library beginChanges];
    for (NSArray *place in args[@"places"]) {
        NSString *pid = place[1];
        [library movePlaylist:place[0] intoFolder:[pid length] ? [library playlistWithPersistentID:pid] : nil];
    }
    [library endChanges];
}

- (void)reinsertPlaylist:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    SLPlaylist *p = args[@"playlist"];
    [library insertPlaylist:p atIndex:[args[@"index"] unsignedIntegerValue]];
    [[SLUndoManager() prepareWithInvocationTarget:self] deletePlaylist:@{@"library": library, @"playlist": p}];
}

- (void)deletePlaylist:(NSDictionary *)args
{
    SLLibrary *library = args[@"library"];
    SLPlaylist *p = args[@"playlist"];
    NSUInteger index = [library indexOfPlaylist:p];
    if (index == NSNotFound) {
        return;
    }
    [[SLUndoManager() prepareWithInvocationTarget:self]
        reinsertPlaylist:@{@"library": library, @"playlist": p, @"index": @(index)}];
    [library removePlaylist:p];
}

@end

void SLUndoRegisterTrackEdit(SLLibrary *library, NSArray *tracks, NSString *actionName)
{
    if ([tracks count] == 0) {
        return;
    }
    SLTagSyncNoteEdit(tracks);
    NSUndoManager *um = SLUndoManager();
    [[um prepareWithInvocationTarget:[SLUndoActions shared]]
        restoreTracks:@{@"library": library, @"pairs": snapshotsOf(tracks)}];
    [um setActionName:actionName];
}

void SLUndoRegisterPlaylistChange(SLLibrary *library, SLPlaylist *playlist, NSString *actionName)
{
    if (playlist == nil || [playlist isSmart]) {
        return;
    }
    NSUndoManager *um = SLUndoManager();
    [[um prepareWithInvocationTarget:[SLUndoActions shared]]
        restorePlaylist:playlistSnapshot(library, playlist)];
    [um setActionName:actionName];
}

void SLUndoRegisterRemoval(SLLibrary *library, id removed, NSDictionary *trashed, NSString *actionName)
{
    if ([removed[@"tracks"] count] == 0) {
        return;
    }
    NSMutableDictionary *args = [NSMutableDictionary dictionaryWithDictionary:
        @{@"library": library, @"removed": removed}];
    if (trashed != nil) {
        args[@"moves"] = trashed;
    }
    NSUndoManager *um = SLUndoManager();
    [[um prepareWithInvocationTarget:[SLUndoActions shared]] restoreRemoved:args];
    [um setActionName:actionName];
}

void SLUndoRegisterPlaylistDeletion(SLLibrary *library, SLPlaylist *playlist)
{
    NSUInteger index = [library indexOfPlaylist:playlist];
    if (index == NSNotFound) {
        return;
    }
    NSUndoManager *um = SLUndoManager();
    [[um prepareWithInvocationTarget:[SLUndoActions shared]]
        reinsertPlaylist:@{@"library": library, @"playlist": playlist, @"index": @(index)}];
    [um setActionName:NSLocalizedString(@"Delete Playlist", nil)];
}

void SLUndoRegisterPlaylistMoves(SLLibrary *library, NSArray *playlists)
{
    NSMutableArray *places = [NSMutableArray array];
    for (SLPlaylist *p in playlists) {
        [places addObject:@[p, p.parentPersistentID ?: @""]];
    }
    NSUndoManager *um = SLUndoManager();
    [[um prepareWithInvocationTarget:[SLUndoActions shared]]
        restoreFolders:@{@"library": library, @"places": places}];
    [um setActionName:NSLocalizedString(@"Move Playlist", nil)];
}

void SLUndoRegisterPlaylistCreation(SLLibrary *library, SLPlaylist *playlist, NSString *actionName)
{
    NSUndoManager *um = SLUndoManager();
    [[um prepareWithInvocationTarget:[SLUndoActions shared]]
        deletePlaylist:@{@"library": library, @"playlist": playlist}];
    [um setActionName:actionName];
}
