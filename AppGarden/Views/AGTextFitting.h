/* Copyright (c) 2026 Simon Peter / SPDX-License-Identifier: BSD-2-Clause */

#import <AppKit/AppKit.h>

/*
 * Cutting text to a box before it is drawn. The string drawing here clips a
 * line that does not fit instead of honouring a truncating line break mode,
 * so callers shorten the string themselves and draw the result.
 */

/* Height of one line in these attributes, rounded up. */
CGFloat AGLineHeight(NSDictionary *attributes);

/* Would the text occupy at most maxLines lines in maxWidth? */
BOOL AGFitsInLines(NSString *text, NSDictionary *attributes,
                   CGFloat maxWidth, CGFloat lineHeight,
                   NSUInteger maxLines);

/* The longest prefix that fits in maxLines lines, with an ellipsis
 * appended; the text itself when it already fits. */
NSString *AGTruncateToLines(NSString *text, NSDictionary *attributes,
                            CGFloat maxWidth, CGFloat lineHeight,
                            NSUInteger maxLines);
