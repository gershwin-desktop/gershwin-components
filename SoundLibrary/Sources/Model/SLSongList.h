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
/// A playlist's own order: no sorting.
extern NSString *const SLColumnPlaylistOrder;

/// The columns of the browser above the song list.
typedef NS_ENUM(NSInteger, SLBrowserColumn) {
    SLBrowserGenre,
    SLBrowserArtist,
    SLBrowserAlbum
};

/// The songs whose name, artist, album artist, album, genre or composer
/// contain every word of the search text (case and accents ignored).
NSArray *SLFilterTracks(NSArray *tracks, NSString *searchText);

/// Sorted by the key; ties are broken the way a record collection is
/// ordered (artist, album, disc, track), so an album always plays in
/// order.  Leading articles ("The", "A", "An") are ignored for names.
NSArray *SLSortTracks(NSArray *tracks, NSString *key, BOOL ascending);

/// The distinct non-empty values of a browser column, sorted.
NSArray *SLBrowserValues(NSArray *tracks, SLBrowserColumn column);
/// The songs within the browser's choice; an empty or nil set takes all.
NSArray *SLTracksInBrowserSelection(NSArray *tracks, NSSet *genres, NSSet *artists, NSSet *albums);

/// What is handed to the player for a list of songs: each file once, in
/// list order, with the track behind each item.
@interface SLPlaybackItems : NSObject
@property (nonatomic, readonly) NSArray *items;    // paths and URLs
@property (nonatomic, readonly) NSArray *tracks;   // SLTrack, one per item
+ (instancetype)itemsForTracks:(NSArray *)tracks;
/// The item index of the track, NSNotFound if it is not among them.
- (NSUInteger)indexOfTrack:(SLTrack *)track;
@end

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
