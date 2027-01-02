/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The bar under the title bar, drawn as the theme draws window toolbars. */
@interface SPBarView : NSView

/* Back (segment 0) and forward (segment 1) as one joined control. */
+ (NSSegmentedControl *)arrowsWithOrigin:(NSPoint)origin
                                  target:(id)target
                                  action:(SEL)action;

@end
