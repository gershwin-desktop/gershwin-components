/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The boot environments bectl lists, and the changes bectl makes to them. */
@interface BootConfigController : NSObject <NSTableViewDataSource, NSTableViewDelegate>
{
    NSView *mainView;
    NSTableView *configTableView;
    NSArray *bootEnvironments;
}

- (NSView *)createMainView;
- (void)refreshConfigurations:(id)sender;
- (void)createBootEnvironment:(id)sender;
- (void)renameBootEnvironment:(id)sender;
- (void)deleteBootEnvironment:(id)sender;
- (void)activateBootEnvironment:(id)sender;
- (void)startBootEnvironmentOnce:(id)sender;
- (void)changeKeptVersions:(id)sender;
- (void)mountBootEnvironment:(id)sender;
- (void)unmountBootEnvironment:(id)sender;
- (void)updateSelectionButtons;
- (void)reloadTable;
- (void)showErrorDialog:(NSString *)title message:(NSString *)message;

@end
