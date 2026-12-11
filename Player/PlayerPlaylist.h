/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerPlaylist_h
#define PlayerPlaylist_h

#import <Foundation/Foundation.h>

/**
 * The ordered list of files and URLs Player plays, and the rules for which
 * one comes next.  Knows nothing about playback, so the order rules can be
 * tested on their own.
 *
 * With shuffle on, the tracks are played in a random order in which every
 * track comes exactly once; previous goes back along that order.
 */
@interface PlayerPlaylist : NSObject
{
    NSMutableArray *_items;
    NSMutableArray *_order;       // playing order, as NSNumber indices into _items
    NSUInteger _position;         // position of the current item in _order
    NSUInteger _currentIndex;
    BOOL _repeat;
    BOOL _repeatOne;
    BOOL _shuffle;
}

@property (nonatomic, assign) BOOL repeat;
/// The current item plays again each time it ends by itself; Next and
/// Previous still move along the list.
@property (nonatomic, assign) BOOL repeatOne;
@property (nonatomic, assign) BOOL shuffle;
/// Index of the item that is loaded, NSNotFound if none.
@property (nonatomic, assign) NSUInteger currentIndex;

- (NSUInteger)count;
- (NSArray *)items;
- (NSString *)itemAtIndex:(NSUInteger)index;
- (NSString *)currentItem;

/// Adds the item unless it is already there; returns its index either way.
- (NSUInteger)addItem:(NSString *)item;
- (void)removeAllItems;

/// Puts an item (added if it is new) in the playing order right after
/// the item at afterIndex, NSNotFound meaning the current one, so it plays
/// next from there: a queue of songs to hear before the rest.  Returns
/// the item's index; the current item itself is left where it is.
- (NSUInteger)placeItem:(NSString *)item afterIndex:(NSUInteger)afterIndex;
/// The indices still to play after the current item, in playing order
/// (without the wrap-around of repeat).
- (NSArray *)upcomingIndexes;

/// The index to play for "Next" and when a track ends, NSNotFound at the end.
- (NSUInteger)indexAfterCurrent;
/// The index to play when the current item ends by itself: the current
/// one again with repeatOne, otherwise the one after it.
- (NSUInteger)indexAfterCurrentEnds;
/// The index to play for "Previous", NSNotFound at the start.
- (NSUInteger)indexBeforeCurrent;

@end

#endif /* PlayerPlaylist_h */
