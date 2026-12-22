/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "NotificationCenter.h"

/**
 * Puts the center's visible notifications on screen as rounded panels in
 * the theme's colors, stacked down from the top right corner, each fading in,
 * fading out again when it expires or is clicked.  What is shown and when
 * it goes is the center's decision; this class only draws it and reports
 * what the user did.
 */
@interface GWNotificationPresenter : NSObject <GWNotificationCenterDelegate>

- (instancetype)initWithCenter:(GWNotificationCenter *)center;

/** Called after a notification closed, for the bus to tell its client. */
@property (nonatomic, copy) void (^closedHandler)(uint32_t identifier, uint32_t reason);
@property (nonatomic, copy) void (^actionHandler)(uint32_t identifier, NSString *key);

/** Starts or stops the countdown of every panel on screen after the center's
    hidesAutomatically changed. */
- (void)expiryPolicyChanged;

/** Takes every panel off the screen at once. */
- (void)removeAllPanels;

/** A banner's colors, from the theme: its background, and the text of its
    rows (0 the program, 1 the summary, 2 the body). */
+ (NSColor *)backgroundColorForUrgency:(NSInteger)urgency;
+ (NSColor *)textColorForRow:(NSUInteger)row;

@end
