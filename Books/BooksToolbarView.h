/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/**
 * The reader toolbar.  It is painted in the gray of the bottom row of the
 * window's title bar, so it continues the title bar, and lays its controls
 * out in groups: controls of one group touch, so the theme draws them as one
 * control, and the groups are a constant gap apart.  Every group but the last
 * is packed from the left edge; the last is right-aligned.
 */
@interface BooksToolbarView : NSView

/// The height every reader's toolbar has.
+ (CGFloat)barHeight;

/// The controls in order, one array per group.  Every control must already
/// be a subview.
@property (nonatomic, copy) NSArray<NSArray<NSView *> *> *groups;

/// Positions the groups; sent again whenever the bar's width changes.
- (void)layoutGroups;

/// A rounded push button of the height every control of the bar has.
+ (NSButton *)buttonWithTitle:(NSString *)title
                       target:(id)target
                       action:(SEL)action
                        width:(CGFloat)width;

@end
