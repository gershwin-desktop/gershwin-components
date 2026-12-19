/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <AppKit/AppKit.h>

/* Builds the pane's view in code and renders a UGPaneViewState into it;
   every change goes through UGDirectoryService. */
@interface UGPaneController : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate>

- (NSView *)createMainView;
- (void)relayoutSubviewsForSize:(NSSize)size;

/* The pane is shown / hidden: read the accounts again, lock again. */
- (void)paneDidAppear;
- (void)paneDidDisappear;

@end
