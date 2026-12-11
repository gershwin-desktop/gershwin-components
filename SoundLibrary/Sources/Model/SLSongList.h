/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLSongList_h
#define SLSongList_h

#import <Foundation/Foundation.h>

@class SLTrack;

// Sort keys, also the song list's column identifiers
extern NSString *const SLColumnName;
extern NSString *const SLColumnArtist;
extern NSString *const SLColumnAlbumArtist;
extern NSString *const SLColumnAlbum;
extern NSString *const SLColumnGenre;
extern NSString *const SLColumnComposer;
extern NSString *const SLColumnYear;
extern NSString *const SLColumnTime;
extern NSString *const SLColumnTrackNumber;
extern NSString *const SLColumnDiscNumber;
extern NSString *const SLColumnRating;
extern NSString *const SLColumnPlayCount;
extern NSString *const SLColumnLastPlayed;
extern NSString *const SLColumnDateAdded;
extern NSString *const SLColumnBitRate;
extern NSString *const SLColumnSampleRate;
extern NSString *const SLColumnSize;
extern NSString *const SLColumnKind;
extern NSString *const SLColumnComments;
extern NSString *const SLColumnGrouping;
extern NSString *const SLColumnBPM;
extern NSString *const SLColumnSkipCount;
extern NSString *const SLColumnLastSkipped;
/// A playlist's own order: no sorting.
extern NSString *const SLColumnPlaylistOrder;

/// The columns of the browser above the song list.
typedef NS_ENUM(NSInteger, SLBrowserColumn) {
    SLBrowserGenre,
    SLBrowserArtist,
    SLBrowserAlbum,
    SLBrowserComposer
};

/// What the search field looks at.
typedef NS_ENUM(NSInteger, SLSearchScope) {
    SLSearchAll,
    SLSearchArtists,
    SLSearchAlbums,
    SLSearchComposers,
    SLSearchSongs
};

/// The artist entry under which compilations are listed in the browser.
extern NSString *const SLCompilationsArtist;

/// The songs whose name, artist, album artist, album, genre or composer
/// contain every word of the search text (case and accents ignored).
NSArray *SLFilterTracks(NSArray *tracks, NSString *searchText);
/// The same, looking only at what the scope names.
NSArray *SLFilterTracksInScope(NSArray *tracks, NSString *searchText, SLSearchScope scope);

/// The songs that are there more than once: the same name and artist
/// (case and accents ignored), in the order given.
NSArray *SLDuplicateTracks(NSArray *tracks);

/// Sorted by the key; ties are broken the way a record collection is
/// ordered (artist, album, disc, track), so an album always plays in
/// order.  Leading articles ("The", "A", "An") are ignored for names, and
/// a song's sort-as fields are used where they are set.
NSArray *SLSortTracks(NSArray *tracks, NSString *key, BOOL ascending);

/// The distinct non-empty values of a browser column, sorted (the
/// compilations entry first among artists).
NSArray *SLBrowserValues(NSArray *tracks, SLBrowserColumn column);
/// The songs among the values chosen in one column; nil or empty takes all.
NSArray *SLTracksInBrowserColumn(NSArray *tracks, SLBrowserColumn column, NSSet *chosen);
/// The songs within the browser's choice; an empty or nil set takes all.
NSArray *SLTracksInBrowserSelection(NSArray *tracks, NSSet *genres, NSSet *artists, NSSet *albums);

/// What is handed to the player for a list of songs: each file once, in
/// list order, with the track behind each item.
@interface SLPlaybackItems : NSObject
@property (nonatomic, readonly) NSArray *items;    // paths and URLs
@property (nonatomic, readonly) NSArray *tracks;   // SLTrack, one per item
+ (instancetype)itemsForTracks:(NSArray *)tracks;
/// Leaves out the songs marked to be skipped, but for the one chosen.
+ (instancetype)itemsForTracks:(NSArray *)tracks chosen:(SLTrack *)chosen;
/// The item index of the track, NSNotFound if it is not among them.
- (NSUInteger)indexOfTrack:(SLTrack *)track;
/// Adds a song after the others, as the player's list adds its item;
/// a song whose file is there already is not added again.  The item
/// index of the song; NSNotFound for a song without a file.
- (NSUInteger)addTrack:(SLTrack *)track;
@end

@class PlayerPlaylist;

/// Queues songs in the player's list: right after the song that plays
/// (next) or after those queued before (anchor: the item index of the
/// last song queued, NSNotFound if none), each kept in the order given.
/// Songs not in the list yet join it.  Returns the new anchor.
NSUInteger SLQueueTracks(PlayerPlaylist *playlist, SLPlaybackItems *items, NSArray *tracks,
                         BOOL next, NSUInteger anchor);

/// The songs still to come, in playing order.
NSArray *SLUpcomingTracks(PlayerPlaylist *playlist, SLPlaybackItems *items);

/// One album of a list: its songs in list order and its cover.
@interface SLAlbum : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, strong) NSMutableArray *tracks;
/// A song of the album with a picture, else its first song.
- (SLTrack *)artworkTrack;
@end

/// The albums of the songs, in the order the list first reaches them.
NSArray *SLAlbumsOfTracks(NSArray *tracks);

#endif /* SLSongList_h */
