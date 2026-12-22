/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UsersPane.h"
#import "UGPaneController.h"

@implementation UsersPane
{
    UGPaneController *_controller;
}

- (id)initWithBundle:(NSBundle *)bundle
{
    if ((self = [super initWithBundle:bundle])) {
        _controller = [[UGPaneController alloc] init];
    }
    return self;
}

- (NSString *)mainNibName
{
    return nil;
}

- (NSView *)loadMainView
{
    if (_mainView == nil) {
        _mainView = [_controller createMainView];
        [self mainViewDidLoad];
    }
    return _mainView;
}

/* The accounts may have changed elsewhere (dscli in a terminal) while the
   pane was hidden, and an open lock must not outlive the pane. */
- (void)didSelect
{
    [super didSelect];
    [_controller paneDidAppear];
}

- (void)didUnselect
{
    [super didUnselect];
    [_controller paneDidDisappear];
}

@end
