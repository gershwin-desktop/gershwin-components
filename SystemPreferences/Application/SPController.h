/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "SPGridView.h"

@class SPWindow;
@class SPPane;

/* Registered so that a second launch can hand its pane to the first. */
extern NSString *const kSystemPreferencesServiceName;

@protocol SystemPreferencesService
- (oneway void)openPane:(NSString *)target;
@end

typedef enum {
  SPPendingNothing,
  SPPendingShow,
  SPPendingClose,
  SPPendingQuit
} SPPending;

/* The application delegate: the window, and which pane is in it. */
@interface SystemPreferences : NSObject <SystemPreferencesService,
                                         SPGridViewTarget,
                                         NSTextFieldDelegate>
{
  SPWindow *_window;
  NSView *_bar;
  NSSegmentedControl *_arrows;  /* back and forward */
  NSSearchField *_searchField;
  NSString *_searched;        /* the search last applied */
  NSArray *_panes;
  SPGridView *_grid;
  SPPane *_current;          /* nil while the overview shows */
  NSView *_currentView;
  NSView *_holder;           /* holds _currentView, as large as it */
  NSView *_box;              /* shows the used part of _holder */
  NSMutableArray *_history;  /* SPPane or NSNull for the overview */
  NSUInteger _position;
  SPPending _pending;
  SPPane *_pendingPane;
  NSString *_launchTarget;
  NSConnection *_connection;
}

- (id)initWithTarget:(NSString *)target;
- (void)registerService;

@end
