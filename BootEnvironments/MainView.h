/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Cocoa/Cocoa.h>

@interface MainView : NSView
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) NSScrollView *tableScrollView;
@property (nonatomic, strong) NSTableView *tableView;
@property (nonatomic, strong) NSButton *createButton;
@property (nonatomic, strong) NSButton *editButton;
@property (nonatomic, strong) NSButton *deleteButton;
@property (nonatomic, strong) NSButton *setActiveButton;
@property (nonatomic, strong) NSButton *mountButton;
@property (nonatomic, strong) NSButton *unmountButton;
@property (nonatomic, strong) NSButton *startOnceButton;
/* "Keep the last N versions": only where NextBSD's updater runs. */
@property (nonatomic, strong) NSPopUpButton *keepPopUp;

/* The column that marks the versions NextBSD's updater made, and the
   control for how many of them it keeps. */
- (void)showNextBSDUpdateControls;
@end
