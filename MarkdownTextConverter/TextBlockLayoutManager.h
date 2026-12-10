/*
 * TextBlockLayoutManager.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef _GNUstep_H_TextBlockLayoutManager
#define _GNUstep_H_TextBlockLayoutManager

#import <AppKit/NSLayoutManager.h>

@class NSTextBlock;

/**
 * A layout manager that draws the backgrounds of text blocks, such as the
 * box behind a Markdown code block.
 *
 * GNUstep keeps NSTextBlock in paragraph styles but its layout manager
 * never asks a block to draw, so a block's background and border do not
 * appear. A text view showing converted Markdown uses this layout manager
 * instead; it lets each block draw once behind all of its lines.
 */
@interface TextBlockLayoutManager : NSLayoutManager

/**
 * The frame of each text block that has glyphs in `glyphRange`, in
 * text container coordinates, keyed by the block. A block spans the full
 * width of the container, from the top of its first line to the bottom of
 * its last line, whatever part of it is in the range.
 */
- (NSMapTable *) textBlockFramesForGlyphRange: (NSRange)glyphRange;

@end

#endif /* _GNUstep_H_TextBlockLayoutManager */
