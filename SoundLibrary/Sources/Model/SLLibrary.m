/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLibrary.h"
#import "SLTrack.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"
#include <math.h>

NSString *const SLLibraryDidChangeNotification = @"SLLibraryDidChangeNotification";

// The library file keeps whole seconds; dates are cut to them when they
// are made, so a saved library reads back equal
static NSDate *wholeSeconds(NSDate *date)
{
    return [NSDate dateWithTimeIntervalSinceReferenceDate:floor([date timeIntervalSinceReferenceDate])];
}

@implementation SLLibrary
{
    NSMutableArray *_tracks;
    NSMutableDictionary *_tracksByID;
    NSMutableDictionary *_tracksByLocation;
    NSMutableDictionary *_tracksByPersistentID;
    NSMutableArray *_playlists;
    NSInteger _nextTrackID;
    NSInteger _nextPlaylistID;
    NSUInteger _batchDepth;
    BOOL _changedInBatch;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _tracks = [NSMutableArray array];
        _tracksByID = [NSMutableDictionary dictionary];
        _tracksByLocation = [NSMutableDictionary dictionary];
        _tracksByPersistentID = [NSMutableDictionary dictionary];
        _playlists = [NSMutableArray array];
        _extraProperties = [NSMutableDictionary dictionary];
        _preservedPlaylists = [NSMutableArray array];
        _libraryPersistentID = [SLTrack makePersistentID];
        _nextTrackID = 1000;
        _nextPlaylistID = 100000;
    }
    return self;
}

#pragma mark - Changes

- (void)beginChanges
{
    _batchDepth++;
}

- (void)endChanges
{
    if (_batchDepth > 0) {
        _batchDepth--;
    }
    if (_batchDepth == 0 && _changedInBatch) {
        _changedInBatch = NO;
        [self didChange];
    }
}

- (void)didChange
{
    _changeCount++;
    if (_batchDepth > 0) {
        _changedInBatch = YES;
        return;
    }
    [self refreshSmartPlaylists];
    [[NSNotificationCenter defaultCenter] postNotificationName:SLLibraryDidChangeNotification
                                                        object:self];
}

#pragma mark - Tracks

- (NSArray *)tracks
{
    return [_tracks copy];
}

- (NSUInteger)count
{
    return [_tracks count];
}

- (SLTrack *)trackWithID:(NSInteger)trackID
{
    return _tracksByID[@(trackID)];
}

- (SLTrack *)trackWithLocation:(NSString *)location
{
    return location ? _tracksByLocation[location] : nil;
}

- (SLTrack *)trackWithPersistentID:(NSString *)persistentID
{
    return persistentID ? _tracksByPersistentID[[persistentID uppercaseString]] : nil;
}

- (NSArray *)musicTracks
{
    NSMutableArray *music = [NSMutableArray array];
    for (SLTrack *t in _tracks) {
        if (!t.podcast) {
            [music addObject:t];
        }
    }
    return music;
}

- (NSArray *)podcastTracks
{
    NSMutableArray *podcasts = [NSMutableArray array];
    for (SLTrack *t in _tracks) {
        if (t.podcast) {
            [podcasts addObject:t];
        }
    }
    return podcasts;
}

- (NSInteger)nextTrackID
{
    return _nextTrackID;
}

- (SLTrack *)addTrack:(SLTrack *)track
{
    SLTrack *existing = [self trackWithLocation:track.location];
    if (existing) {
        return existing;
    }
    if (track.trackID <= 0 || _tracksByID[@(track.trackID)] != nil) {
        while (_tracksByID[@(_nextTrackID)] != nil) {
            _nextTrackID++;
        }
        track.trackID = _nextTrackID++;
    } else if (track.trackID >= _nextTrackID) {
        _nextTrackID = track.trackID + 1;
    }
    if ([track.persistentID length] == 0 || [self trackWithPersistentID:track.persistentID]) {
        track.persistentID = [SLTrack makePersistentID];
    }
    track.persistentID = [track.persistentID uppercaseString];
    if (track.dateAdded == nil) {
        track.dateAdded = wholeSeconds([NSDate date]);
    }
    [_tracks addObject:track];
    _tracksByID[@(track.trackID)] = track;
    _tracksByPersistentID[track.persistentID] = track;
    if (track.location) {
        _tracksByLocation[track.location] = track;
    }
    [self didChange];
    return track;
}

- (void)removeTracks:(NSArray *)tracks
{
    if ([tracks count] == 0) {
        return;
    }
    NSMutableSet *ids = [NSMutableSet set];
    for (SLTrack *t in tracks) {
        if (_tracksByID[@(t.trackID)] != t) {
            continue;
        }
        [ids addObject:@(t.trackID)];
        [_tracks removeObjectIdenticalTo:t];
        [_tracksByID removeObjectForKey:@(t.trackID)];
        [_tracksByPersistentID removeObjectForKey:t.persistentID];
        if (t.location) {
            [_tracksByLocation removeObjectForKey:t.location];
        }
    }
    for (SLPlaylist *p in _playlists) {
        NSIndexSet *gone = [p.trackIDs indexesOfObjectsPassingTest:^BOOL(id obj, NSUInteger i, BOOL *stop) {
            return [ids containsObject:obj];
        }];
        [p.trackIDs removeObjectsAtIndexes:gone];
    }
    [self didChange];
}

- (BOOL)setLocation:(NSString *)location ofTrack:(SLTrack *)track
{
    if ([location isEqual:track.location]) {
        return YES;
    }
    if (location && _tracksByLocation[location] != nil) {
        return NO;
    }
    if (track.location && _tracksByLocation[track.location] == track) {
        [_tracksByLocation removeObjectForKey:track.location];
    }
    track.location = location;
    if (location && _tracksByID[@(track.trackID)] == track) {
        _tracksByLocation[location] = track;
    }
    [self didChange];
    return YES;
}

- (NSArray *)relocateMissingTracksFrom:(NSString *)oldFolder to:(NSString *)newFolder
                                exists:(BOOL (^)(NSString *path))exists
{
    NSString *prefix = [oldFolder hasSuffix:@"/"] ? oldFolder : [oldFolder stringByAppendingString:@"/"];
    NSMutableArray *found = [NSMutableArray array];
    [self beginChanges];
    for (SLTrack *t in [_tracks copy]) {
        NSString *path = [t path];
        if (!t.missing || ![path hasPrefix:prefix]) {
            continue;
        }
        NSString *candidate = [newFolder stringByAppendingPathComponent:[path substringFromIndex:[prefix length]]];
        if (exists(candidate)
            && [self setLocation:[[NSURL fileURLWithPath:candidate] absoluteString] ofTrack:t]) {
            t.missing = NO;
            [found addObject:t];
        }
    }
    [self endChanges];
    return found;
}

- (id)removeTracksRemembering:(NSArray *)tracks
{
    NSMutableArray *kept = [NSMutableArray array];
    NSMutableSet *ids = [NSMutableSet set];
    for (SLTrack *t in tracks) {
        if (_tracksByID[@(t.trackID)] == t) {
            [kept addObject:t];
            [ids addObject:@(t.trackID)];
        }
    }
    // The playlists' songs before, for those the removal changes
    NSMutableArray *playlists = [NSMutableArray array];
    for (SLPlaylist *p in _playlists) {
        for (NSNumber *n in p.trackIDs) {
            if ([ids containsObject:n]) {
                [playlists addObject:@[p, [p.trackIDs copy]]];
                break;
            }
        }
    }
    [self removeTracks:kept];
    return @{@"tracks": kept, @"playlists": playlists};
}

- (void)restoreRemovedTracks:(id)removed
{
    [self beginChanges];
    for (SLTrack *t in removed[@"tracks"]) {
        [self addTrack:t];
    }
    for (NSArray *entry in removed[@"playlists"]) {
        SLPlaylist *p = entry[0];
        p.trackIDs = [entry[1] mutableCopy];
    }
    [self refreshSmartPlaylists];
    [self didChange];
    [self endChanges];
}

- (void)noteTrackPlayed:(SLTrack *)track at:(NSDate *)date
{
    track.playCount += 1;
    track.playDate = wholeSeconds(date);
    [self didChange];
}

- (void)noteTrackSkipped:(SLTrack *)track at:(NSDate *)date
{
    track.skipCount += 1;
    track.skipDate = wholeSeconds(date);
    [self didChange];
}

- (void)tracksDidChange:(NSArray *)tracks
{
    [self didChange];
}

#pragma mark - Playlists

- (NSArray *)playlists
{
    return [_playlists copy];
}

- (SLPlaylist *)playlistWithID:(NSInteger)playlistID
{
    for (SLPlaylist *p in _playlists) {
        if (p.playlistID == playlistID) {
            return p;
        }
    }
    return nil;
}

- (SLPlaylist *)playlistWithPersistentID:(NSString *)persistentID
{
    for (SLPlaylist *p in _playlists) {
        if ([p.persistentID caseInsensitiveCompare:persistentID] == NSOrderedSame) {
            return p;
        }
    }
    return nil;
}

- (void)addPlaylist:(SLPlaylist *)playlist
{
    if (playlist.playlistID <= 0 || [self playlistWithID:playlist.playlistID]) {
        while ([self playlistWithID:_nextPlaylistID]) {
            _nextPlaylistID++;
        }
        playlist.playlistID = _nextPlaylistID++;
    } else if (playlist.playlistID >= _nextPlaylistID) {
        _nextPlaylistID = playlist.playlistID + 1;
    }
    if ([playlist.persistentID length] == 0 || [self playlistWithPersistentID:playlist.persistentID]) {
        playlist.persistentID = [SLTrack makePersistentID];
    }
    if ([playlist.name length] == 0) {
        playlist.name = [self uniquePlaylistName:@"untitled playlist"];
    }
    [_playlists addObject:playlist];
    [self didChange];
}

- (SLPlaylist *)addPlaylistNamed:(NSString *)name smartRules:(SLSmartRules *)rules
{
    SLPlaylist *p = [[SLPlaylist alloc] init];
    p.name = name;
    p.smartRules = rules;
    [self addPlaylist:p];
    if (rules && !rules.liveUpdating) {
        // A list that does not follow the library is filled once, now
        [self fillSmartPlaylist:p];
    }
    return p;
}

- (SLPlaylist *)addFolderNamed:(NSString *)name
{
    SLPlaylist *p = [[SLPlaylist alloc] init];
    p.name = [name length] > 0 ? name : [self uniquePlaylistName:@"untitled folder"];
    p.folder = YES;
    [self addPlaylist:p];
    return p;
}

- (SLPlaylist *)parentOfPlaylist:(SLPlaylist *)playlist
{
    if ([playlist.parentPersistentID length] == 0) {
        return nil;
    }
    SLPlaylist *parent = [self playlistWithPersistentID:playlist.parentPersistentID];
    return parent.folder && parent != playlist ? parent : nil;
}

- (NSArray *)childrenOfPlaylist:(SLPlaylist *)folder
{
    NSMutableArray *children = [NSMutableArray array];
    for (SLPlaylist *p in _playlists) {
        if ([self parentOfPlaylist:p] == folder) {
            [children addObject:p];
        }
    }
    return children;
}

// A file from elsewhere may put two folders into each other: each is
// visited once
- (void)collectDescendantsOf:(SLPlaylist *)folder into:(NSMutableArray *)all seen:(NSHashTable *)seen
{
    if (!folder.folder) {
        return;
    }
    [seen addObject:folder];
    for (SLPlaylist *child in [self childrenOfPlaylist:folder]) {
        if ([seen containsObject:child]) {
            continue;
        }
        [seen addObject:child];
        [self collectDescendantsOf:child into:all seen:seen];
        [all addObject:child];
    }
}

- (NSArray *)descendantsOfPlaylist:(SLPlaylist *)folder
{
    NSMutableArray *all = [NSMutableArray array];
    [self collectDescendantsOf:folder into:all seen:[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]];
    return all;
}

- (BOOL)movePlaylist:(SLPlaylist *)playlist intoFolder:(SLPlaylist *)folder
{
    if (folder != nil && (!folder.folder || folder == playlist
                          || [[self descendantsOfPlaylist:playlist] indexOfObjectIdenticalTo:folder] != NSNotFound)) {
        return NO;
    }
    if ([self parentOfPlaylist:playlist] == folder) {
        return YES;
    }
    playlist.parentPersistentID = folder.persistentID;
    [self didChange];
    return YES;
}

- (void)removePlaylist:(SLPlaylist *)playlist
{
    [_playlists removeObjectIdenticalTo:playlist];
    [self didChange];
}

- (void)insertPlaylist:(SLPlaylist *)playlist atIndex:(NSUInteger)index
{
    if ([_playlists indexOfObjectIdenticalTo:playlist] != NSNotFound) {
        return;
    }
    [self addPlaylist:playlist];
    [_playlists removeObjectIdenticalTo:playlist];
    [_playlists insertObject:playlist atIndex:MIN(index, [_playlists count])];
    [self didChange];
}

- (NSUInteger)indexOfPlaylist:(SLPlaylist *)playlist
{
    return [_playlists indexOfObjectIdenticalTo:playlist];
}

- (void)setTrackIDs:(NSArray *)trackIDs ofPlaylist:(SLPlaylist *)playlist
{
    if ([playlist isSmart]) {
        return;
    }
    playlist.trackIDs = [trackIDs mutableCopy];
    [self refreshSmartPlaylists];
    [self didChange];
}

- (void)renamePlaylist:(SLPlaylist *)playlist to:(NSString *)name
{
    if ([name length] == 0 || [name isEqual:playlist.name]) {
        return;
    }
    playlist.name = name;
    [self didChange];
}

- (void)setSmartRules:(SLSmartRules *)rules ofPlaylist:(SLPlaylist *)playlist
{
    playlist.smartRules = rules;
    if (playlist.foreignSmart) {
        // Its old rules data would contradict the new rules in every reader
        playlist.foreignSmart = NO;
        [playlist.extraProperties removeObjectForKey:@"Smart Info"];
        [playlist.extraProperties removeObjectForKey:@"Smart Criteria"];
    }
    [self fillSmartPlaylist:playlist];
    [self didChange];
}

- (NSString *)uniquePlaylistName:(NSString *)base
{
    NSMutableSet *names = [NSMutableSet set];
    for (SLPlaylist *p in _playlists) {
        if (p.name) {
            [names addObject:p.name];
        }
    }
    if (![names containsObject:base]) {
        return base;
    }
    NSUInteger n = 2;
    while ([names containsObject:[NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n]]) {
        n++;
    }
    return [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n];
}

- (void)fillSmartPlaylist:(SLPlaylist *)playlist
{
    if (!playlist.smartRules) {
        return;
    }
    NSArray *tracks = [playlist.smartRules tracksMatchingTracks:_tracks now:[NSDate date]
                                                           seed:playlist.persistentID];
    NSMutableArray *ids = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (SLTrack *t in tracks) {
        [ids addObject:@(t.trackID)];
    }
    playlist.trackIDs = ids;
}

- (void)refreshSmartPlaylists
{
    for (SLPlaylist *p in _playlists) {
        if (p.smartRules.liveUpdating) {
            [self fillSmartPlaylist:p];
        }
    }
}

- (NSArray *)tracksOfPlaylist:(SLPlaylist *)playlist
{
    if (playlist.folder) {
        NSMutableArray *tracks = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        for (SLPlaylist *child in [self descendantsOfPlaylist:playlist]) {
            if (child.folder) {
                continue;
            }
            for (SLTrack *t in [self tracksOfPlaylist:child]) {
                if (![seen containsObject:@(t.trackID)]) {
                    [seen addObject:@(t.trackID)];
                    [tracks addObject:t];
                }
            }
        }
        return tracks;
    }
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:[playlist.trackIDs count]];
    for (NSNumber *n in playlist.trackIDs) {
        SLTrack *t = _tracksByID[n];
        if (t) {
            [tracks addObject:t];
        }
    }
    return tracks;
}

- (void)addTracks:(NSArray *)tracks toPlaylist:(SLPlaylist *)playlist atIndex:(NSUInteger)index
{
    if ([playlist isSmart] || playlist.folder || [tracks count] == 0) {
        return;
    }
    NSMutableArray *ids = [NSMutableArray array];
    for (SLTrack *t in tracks) {
        if (_tracksByID[@(t.trackID)] == t) {
            [ids addObject:@(t.trackID)];
        }
    }
    if (index > [playlist.trackIDs count]) {
        index = [playlist.trackIDs count];
    }
    [playlist.trackIDs insertObjects:ids
                           atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(index, [ids count])]];
    [self didChange];
}

- (void)removeRows:(NSIndexSet *)rows fromPlaylist:(SLPlaylist *)playlist
{
    if ([playlist isSmart]) {
        return;
    }
    NSMutableIndexSet *valid = [rows mutableCopy];
    [valid removeIndexesInRange:NSMakeRange([playlist.trackIDs count], NSNotFound - [playlist.trackIDs count])];
    [playlist.trackIDs removeObjectsAtIndexes:valid];
    [self didChange];
}

- (void)moveRows:(NSIndexSet *)rows inPlaylist:(SLPlaylist *)playlist toIndex:(NSUInteger)index
{
    if ([playlist isSmart] || [rows count] == 0) {
        return;
    }
    NSMutableArray *ids = playlist.trackIDs;
    if ([rows lastIndex] >= [ids count]) {
        return;
    }
    NSArray *moving = [ids objectsAtIndexes:rows];
    // Rows above the drop point move it up as they leave
    NSUInteger above = [rows countOfIndexesInRange:NSMakeRange(0, MIN(index, [ids count]))];
    [ids removeObjectsAtIndexes:rows];
    NSUInteger at = MIN(index - above, [ids count]);
    [ids insertObjects:moving
             atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(at, [moving count])]];
    [self didChange];
}

@end

void SLFoldersOfMove(NSString *oldPath, NSString *newPath,
                     NSString **oldFolder, NSString **newFolder)
{
    NSArray *from = [[oldPath stringByStandardizingPath] pathComponents];
    NSArray *to = [[newPath stringByStandardizingPath] pathComponents];
    NSUInteger shared = 0;
    // The file name must match before any folder counts as moved along
    while (shared < [from count] - 1 && shared < [to count] - 1
           && [from[[from count] - 1 - shared] isEqual:to[[to count] - 1 - shared]]) {
        shared++;
    }
    if (shared == 0) {
        *oldFolder = [oldPath stringByDeletingLastPathComponent];
        *newFolder = [newPath stringByDeletingLastPathComponent];
        return;
    }
    *oldFolder = [NSString pathWithComponents:[from subarrayWithRange:NSMakeRange(0, [from count] - shared)]];
    *newFolder = [NSString pathWithComponents:[to subarrayWithRange:NSMakeRange(0, [to count] - shared)]];
}
