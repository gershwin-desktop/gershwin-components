/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLBars_h
#define PLBars_h

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

/// A bar's buttons with METRICS_SPACE_8 / 2 above and below.
static const CGFloat PLBarHeight = METRICS_BEVEL_BUTTON_HEIGHT + METRICS_SPACE_8;

/**
 * A bar along the bottom (or top) of the window or a pane, shaded as
 * the theme shades toolbars so it matches the toolbar above.
 */
@interface PLBarView : NSView
/// The dividing line is at the top (a bar at the bottom), else at the
/// bottom (a bar at the top).
@property (nonatomic, assign) BOOL hairlineAtTop;
@end

/// A bevel button showing glyph NAME, as in a window's bottom bar.
NSButton *PLMakeBarButton(NSString *glyph, id target, SEL action, NSString *toolTip);

/// Lays out VIEWS from X along a bar, METRICS_SPACE_8 apart, centered
/// on its height; returns where the next would go.
CGFloat PLPlaceInBar(NSArray *views, NSView *bar, CGFloat x);

#endif /* PLBars_h */
