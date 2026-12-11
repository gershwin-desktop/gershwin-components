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

#endif /* SLCovers_h */
