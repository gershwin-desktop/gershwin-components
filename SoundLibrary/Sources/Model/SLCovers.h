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

#endif /* SLCovers_h */
