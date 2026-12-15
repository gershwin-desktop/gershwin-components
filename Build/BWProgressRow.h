/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class BWProgressRow;

@protocol BWProgressRowDelegate <NSObject>
/* The stop button was pressed; the build decides what stopping means. */
- (void)progressRowDidRequestStop:(BWProgressRow *)row;
@end

/* What the build is doing, how far it got, and a button to stop it, laid
 * out like a row of the file manager's progress window: the icon on the
 * left, a title line, the bar with a round stop button at its end, and a
 * dimmed status line under it. Build does not link the file manager, so
 * the layout is repeated here with the same measurements. */
@interface BWProgressRow : NSView

/* The size the row is made for; the window is as big as one row. */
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

/* The stop button, for the key equivalent and for tests. */
- (NSButton *)stopButton;
- (NSProgressIndicator *)bar;

@end
