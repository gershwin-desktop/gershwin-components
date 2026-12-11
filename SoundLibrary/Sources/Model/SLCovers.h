/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLCovers_h
#define SLCovers_h

#import <Foundation/Foundation.h>

/**
 * What the grid and Album Flow show: covers, loaded only as they come
 * into view and kept at the size they are shown at.
 */

/// The pixel size of a picture of SIZE scaled to fit within LIMIT on its
/// longer side, never enlarged; zero for an empty picture.
NSSize SLThumbnailSize(NSSize size, CGFloat limit);

/// The items of a carousel of COUNT worth loading when SELECTED is in
/// front: RADIUS on either side of it, within the list.
NSRange SLCoverRange(NSUInteger selected, NSUInteger count, NSUInteger radius);

/**
 * The rows of the Album view: the songs of each group (an album, or a
 * podcast's episodes) in turn, each group at least as many rows as its
 * picture is tall, NSNull in the rows that pad it.  Made once each time
 * the list changes; finding the group of a row is a binary search.
 */
@interface SLAlbumRowLayout : NSObject

/// GROUPS answer -tracks (SLAlbum does); MINIMUM gives the rows a group
/// needs at least (its picture's height), nil for no minimum.
- (instancetype)initWithGroups:(NSArray *)groups minimumRows:(NSUInteger (^)(id group))minimum;

@property (nonatomic, readonly) NSArray *groups;
/// Songs and NSNull, as the table shows them.
@property (nonatomic, readonly) NSArray *rows;
/// The songs alone, in the order shown.
@property (nonatomic, readonly) NSArray *tracks;

- (NSRange)rowsOfGroup:(NSUInteger)group;
/// The group a row belongs to, padding included; NSNotFound past the end.
- (NSUInteger)groupOfRow:(NSUInteger)row;
/// Where the song of a row is among -tracks; NSNotFound for padding.
- (NSUInteger)trackIndexOfRow:(NSUInteger)row;

@end

/**
 * One cover of the grid or Album Flow: an album, a podcast or a radio
 * station, with the two lines of its caption and what it stands for.
 */
@interface SLCoverItem : NSObject
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, copy) NSString *subtitle;
/// Drawn on the cover's corner (a podcast's unplayed episodes), nil for none.
@property (nonatomic, readonly, copy) NSString *badge;
/// The SLAlbum, Podcast or RadioStation shown.
@property (nonatomic, readonly, strong) id object;
/// The songs or episodes beneath the cover, as a group of the Album view.
@property (nonatomic, copy) NSArray *tracks;
+ (instancetype)itemWithTitle:(NSString *)title subtitle:(NSString *)subtitle
                        badge:(NSString *)badge object:(id)object;
@end

/// The covers of SLAlbum objects: the album's songs beneath each.
NSArray *SLCoverItemsOfAlbums(NSArray *albums);
/// The covers of Podcast objects, titled by name (else the feed's
/// address), badged with what UNPLAYED counts (nil: no badges).
NSArray *SLCoverItemsOfPodcasts(NSArray *shows, NSInteger (^unplayed)(id show));
/// The covers of RadioStation objects.
NSArray *SLCoverItemsOfStations(NSArray *stations);
/// The badge for a number of unplayed episodes: nil for none.
NSString *SLUnplayedBadge(NSInteger count);

/// The index of the item in ITEMS standing for OBJECT (compared with
/// -isEqual:), NSNotFound if none does.
NSUInteger SLIndexOfCoverObject(NSArray *items, id object);

/// The songs of the items at INDEXES, cover by cover: what the list
/// below the grid shows.
NSArray *SLTracksOfCoverItems(NSArray *items, NSIndexSet *indexes);
/// The indexes of the items with any of TRACKS beneath them: the covers
/// to choose again when the covers are made anew.
NSIndexSet *SLIndexesOfCoverItemsWithTracks(NSArray *items, NSArray *tracks);
/**
 * The height of the covers above a list in a pane of HEIGHT: FRACTION
 * of it, kept so that both the covers and the list keep their minimum
 * heights where there is room for both.
 */
CGFloat SLCoverPaneHeight(CGFloat height, double fraction, CGFloat minCovers, CGFloat minList);

#endif /* SLCovers_h */
