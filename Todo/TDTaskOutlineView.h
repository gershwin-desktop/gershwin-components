/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The task list: a stitched leather/parchment panel behind the task
 * rows and their (one level of) subtasks. */
@interface TDTaskOutlineView : NSOutlineView
{
  NSString *_emptyMessage;
}

/* Hint drawn centered in the visible area while there are no rows. */
- (void)setEmptyMessage: (NSString *)message;

@end
