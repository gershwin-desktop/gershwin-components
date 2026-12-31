/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class BWProgressRow;

@protocol BWProgressRowDelegate <NSObject>
/* The stop button was pressed; the delegate decides what stopping means. */
- (void)progressRowDidRequestStop:(BWProgressRow *)row;
@end

/* What a task is doing, how far it got, and a button to stop it. The icon
 * is on the left, beside it a title line, the bar with a round stop button
 * at its end, and a smaller status line under it. This is the row of the
 * file manager's progress window, which does not link this library: its
 * measurements, fonts and colors are repeated here and must stay the same
 * in both. */
@interface BWProgressRow : NSView

/* The size the row is made for. */
+ (NSSize)preferredSize;

/* Not retained: the delegate owns the row. */
@property (nonatomic, assign) id<BWProgressRowDelegate> delegate;

- (void)setIcon:(NSImage *)icon;

/* "Building TextEdit". */
@property (nonatomic, copy) NSString *title;

/* "12 of 340 files - About 30 seconds". */
@property (nonatomic, copy) NSString *status;

/* For as long as there is no telling how much is left. */
- (void)setIndeterminate:(BOOL)flag;
- (BOOL)isIndeterminate;

/* Makes the bar determinate and empty. */
- (void)setMaxValue:(double)value;
- (double)maxValue;

- (void)setDoubleValue:(double)value;
- (double)doubleValue;

/* Off once stopping has begun: a second press would only stop twice. */
- (void)setStopEnabled:(BOOL)flag;
- (BOOL)isStopEnabled;

/* For work that cannot be stopped: a row without a stop button. */
- (void)setStopHidden:(BOOL)flag;

/* For a row at rest: neither bar nor stop button, the lines in the middle. */
- (void)setProgressHidden:(BOOL)flag;

/* Another color than that of text for the status, to point out an error;
 * nil is the usual one. */
- (void)setStatusColor:(NSColor *)color;

/* The stop button, for the key equivalent and for tests. */
- (NSButton *)stopButton;
- (NSProgressIndicator *)bar;

@end
