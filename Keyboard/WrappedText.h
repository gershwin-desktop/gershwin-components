/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The height a wrapping label of this width needs to show all of its text,
   which takes more lines in some languages.  -[NSCell cellSizeForBounds:]
   does not wrap in GNUstep, so the text itself is measured, as wide as the
   label less the padding of its cell. */
static inline CGFloat WrappedTextHeight(NSString *text, NSFont *font, CGFloat width)
{
    const CGFloat cellPadding = 4.0;
    const NSRect bounds = [text boundingRectWithSize:NSMakeSize(width - 2 * cellPadding, 1e6)
                                             options:NSStringDrawingUsesLineFragmentOrigin
                                          attributes:@{NSFontAttributeName: font}];
    return ceil(NSHeight(bounds)) + 2;
}
