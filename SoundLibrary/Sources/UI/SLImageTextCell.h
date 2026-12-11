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
@end

#endif /* SLImageTextCell_h */
