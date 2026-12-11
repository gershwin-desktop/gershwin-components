/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPrintout_h
#define SLPrintout_h

#import <Foundation/Foundation.h>

/**
 * What a printed song list says: one row per song with its number in the
 * list, name, time, artist and album, each cut to fit its column, and the
 * totals under it.  The page layout itself is the window controller's.
 */

/// The column titles of a printed list, in the order of a row.
NSArray *SLPrintoutColumnTitles(void);

/// One row of strings per song: "1", name, "3:05", artist, album.
/// Missing values are empty strings; long ones end in an ellipsis.
NSArray *SLPrintoutRows(NSArray *tracks);

/// The line under the list: "12 songs, 49.5 minutes, 68.2 MB".
NSString *SLPrintoutTotals(NSArray *tracks);

/// TEXT cut to at most LIMIT characters, ending in an ellipsis when cut.
NSString *SLPrintoutFit(NSString *text, NSUInteger limit);

#endif /* SLPrintout_h */
