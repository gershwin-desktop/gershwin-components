/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* About This Computer: the model, the processor, the memory, the system
 * (AboutComputerInfo, plain Foundation so its unit test runs headless),
 * read again each time it
 * opens (Q421).  A click on the model shows the serial number, asked from
 * root through sudo -A only then (Q412); More Info... opens System
 * Profiler where it is installed (Q422). */
@interface MBAboutPanel : NSObject <NSWindowDelegate>

/* With System Profiler as found among the applications or on PATH. */
+ (instancetype)sharedPanel;

/* profilerPath nil: no More Info... button. */
- (instancetype)initWithSystemProfiler:(NSString *)profilerPath;

/* Reads the machine and shows the panel. */
- (void)showPanel:(id)sender;

/* Shows info (AboutComputerCurrentInfo's keys) instead, for the tests. */
- (void)showInfo:(NSDictionary *)info;

/* For the tests. */
@property (nonatomic, readonly) NSWindow *window;
/* The labels' and values' fields, top to bottom, and the headline. */
@property (nonatomic, readonly) NSArray *labelFields;
@property (nonatomic, readonly) NSArray *valueFields;
@property (nonatomic, readonly) NSTextField *modelField;
@property (nonatomic, readonly) NSTextField *manufacturerField;
@property (nonatomic, readonly) NSButton *moreInfoButton;
- (void)toggleHeadline:(id)sender;

@end
