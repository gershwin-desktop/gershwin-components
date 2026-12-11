/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLImageTextCell_h
#define PLImageTextCell_h

#import <AppKit/AppKit.h>

/// A text cell with a small picture before the text (source list rows).
@interface PLImageTextCell : NSTextFieldCell
@property (nonatomic, strong) NSImage *image;
@end

#endif /* PLImageTextCell_h */
