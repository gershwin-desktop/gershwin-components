/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPlaylist_h
#define SLPlaylist_h

#import <Foundation/Foundation.h>

@class SLSmartRules;

/**
 * A playlist the user made: an ordered list of track IDs (a song may come
 * more than once), or, with rules, a smart playlist whose songs the
 * library works out.
 */
@interface SLPlaylist : NSObject

@property (nonatomic, assign) NSInteger playlistID;
@property (nonatomic, copy) NSString *persistentID;
@property (nonatomic, copy) NSString *name;
/// NSNumber track IDs, in the playlist's order.  For a smart playlist:
/// its songs when last worked out (what a foreign reader sees).
@property (nonatomic, strong) NSMutableArray *trackIDs;
/// nil for a plain playlist.
@property (nonatomic, strong) SLSmartRules *smartRules;
/// A smart playlist from another program, whose rules this one cannot
/// read: it keeps the songs it had and its rules data is written back.
@property (nonatomic, assign) BOOL foreignSmart;
/// A folder holds playlists, not songs; its songs are theirs.
@property (nonatomic, assign) BOOL folder;
/// The folder the playlist is in, nil at the top.
@property (nonatomic, copy) NSString *parentPersistentID;
/// What the library file holds for the playlist beyond the known keys.
@property (nonatomic, strong) NSMutableDictionary *extraProperties;
/// The playlist's row in the library database, 0 while it has none.
@property (nonatomic, assign) long long storeRow;

- (BOOL)isSmart;

@end

#endif /* SLPlaylist_h */
