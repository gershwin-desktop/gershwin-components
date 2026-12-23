/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class BTPreferencesController;

@protocol BTPreferencesControllerDelegate <NSObject>
- (void)preferencesControllerDidClose:(BTPreferencesController *)controller;
@end

/** The window for BTSettings; a change counts at once. */
@interface BTPreferencesController : NSObject <NSWindowDelegate>
{
    NSWindow *_window;
    NSButton *_layersButton;
    NSButton *_allUsersButton;
    id<BTPreferencesControllerDelegate> _delegate;
}

/** Not retained. */
@property (nonatomic, assign) id<BTPreferencesControllerDelegate> delegate;
- (NSWindow *)window;
- (void)showWindow;

@end
