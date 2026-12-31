/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BWProgressRow.h"

/* The progress window for everything that takes long, so that it looks the
   same in every application, and the same as the file manager's: use this
   rather than a window of your own. It holds the one row most tasks need,
   near the top of the screen or where the user last put it, below the panels
   of other tasks. Closing only puts it away while the task goes on; Escape
   stops the only task like its row's button.

   The title and the tool tip of the stop button are looked up in the
   application's own Localizable.strings ("Progress", "Stop"). */
@interface BWProgressPanel : NSPanel

/* The delegate is not retained. The place is kept under the name. */
- (instancetype)initWithRowDelegate:(id<BWProgressRowDelegate>)delegate autosaveName:(NSString *)name;

/* The first of the rows. */
@property (nonatomic, readonly) BWProgressRow *row;

/* The rows from the top down, for several tasks at once; a line is between
   them. Beyond four a scroller appears. The top edge of the window stays. */
@property (nonatomic, copy) NSArray *rows;

/* Something more below the row, for as long as it is needed; nil takes it
   away. The window grows downwards by the height of the view. */
- (void)setAccessoryView:(NSView *)view;
- (NSView *)accessoryView;

@end
