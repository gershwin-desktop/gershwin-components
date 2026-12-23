/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BWProgressRow.h"

/* The window of the file manager's long-running operations with the one row
   a task needs, near the top of the screen or where the user last put it,
   below the panels of other tasks. Closing only puts it away while the task
   goes on; Escape stops the task like the row's button. */
@interface BWProgressPanel : NSPanel

/* The delegate is not retained. The place is kept under the name. */
- (instancetype)initWithRowDelegate:(id<BWProgressRowDelegate>)delegate autosaveName:(NSString *)name;

@property (nonatomic, readonly) BWProgressRow *row;

/* Something more below the row, for as long as it is needed; nil takes it
   away. The window grows downwards by the height of the view. */
- (void)setAccessoryView:(NSView *)view;
- (NSView *)accessoryView;

@end
