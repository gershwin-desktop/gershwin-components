/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLEventGrouping_h
#define PLEventGrouping_h

#import <Foundation/Foundation.h>

/// How the photos of an import are split into events.  Stored in the
/// preferences by raw value.
typedef NS_ENUM(NSInteger, PLEventSplit) {
    /// An event for each day photos were taken on
    PLEventSplitDay,
    /// An event for each week (Monday to Sunday)
    PLEventSplitWeek,
    /// A new event where more than eight hours pass between two photos
    PLEventSplitGap,
    /// One event for everything imported at once
    PLEventSplitImport
};

/// The gap that starts a new event for PLEventSplitGap.
extern const NSTimeInterval PLEventGapInterval;

/// The day a date falls on, local time, counted from January 1, 2001.
NSInteger PLDayNumber(NSDate *date);

/**
 * The photos of one import (PLPhoto) grouped into events: sorted by the
 * date they were taken (those without one last, by name), then split
 * as SPLIT says.  Returns arrays of photos, the earliest event first.
 */
NSArray *PLGroupPhotosIntoEvents(NSArray *photos, PLEventSplit split);

/// The name an event is given: the span of days its photos were taken
/// on, or "Imported Jun 1, 2024" when none says when it was taken.
NSString *PLEventNameForPhotos(NSArray *photos);

#endif /* PLEventGrouping_h */
