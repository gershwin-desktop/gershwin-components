/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import <AppKit/AppKit.h>
#import <PaneTabs/TabbedPane.h>

@interface KeyboardController : NSObject <PaneTab, NSTableViewDataSource, NSTableViewDelegate>
{
    NSView *mainView;
    NSBox *keyboardTypeBox;
    NSTableView *layoutTable;
    NSTableView *variantTable;
    NSScrollView *layoutScroll;
    NSScrollView *variantScroll;
    NSTextField *statusLabel;
    NSTextField *tryTextField;
    NSButton *commandKeyboardCheckbox;
    NSPopUpButton *keyboardTypePopup;

    NSDictionary *layouts;
    NSDictionary *variantsByLayout;
    NSString *setxkbmapPath;

    NSArray *sortedLayouts;
    NSArray *currentVariants;

    NSString *lastAppliedLayout;
    NSString *lastAppliedVariant;
    NSString *lastAppliedKeyboardType;

    BOOL metadataLoaded;
    BOOL isRefreshing;
}

- (void)relayoutWithWidth:(CGFloat)width;
- (void)refreshFromSystem;
- (IBAction)applySelection:(id)sender;
- (IBAction)commandKeyboardCheckboxChanged:(id)sender;
- (IBAction)keyboardTypeChanged:(id)sender;

@end
