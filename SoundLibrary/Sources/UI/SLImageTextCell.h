/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLImageTextCell_h
#define SLImageTextCell_h

#import <AppKit/AppKit.h>

/// A text cell with a small picture before the text (source list rows,
/// the playing song's speaker).
@interface SLImageTextCell : NSTextFieldCell
@property (nonatomic, strong) NSImage *image;
/// A count drawn at the right in a pill (the source list's unplayed
/// episodes), nil for none.
@property (nonatomic, copy) NSString *badge;
@end

#endif /* SLImageTextCell_h */
