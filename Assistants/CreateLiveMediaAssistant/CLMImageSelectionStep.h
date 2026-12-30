/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMImageSelectionStep.h
// Create Live Media Assistant - Image Selection Step
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>

@class CLMController;
@class CLMHintTableView;

@interface CLMImageSelectionStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    __weak CLMController *_controller;
    NSPopUpButton *_repositoryPopUp;
    CLMHintTableView *_releaseTableView;
    NSArrayController *_releaseArrayController;
    NSButton *_prereleaseCheckbox;
    NSTextField *_dateLabel;
    NSTextField *_sizeLabel;
    NSProgressIndicator *_loadingIndicator;
    NSButton *_retryButton;
    NSMutableArray *_availableReleases;
    NSString *_requestedURL;
    NSUInteger _loadGeneration;
    BOOL _isLoading;
}

@property (nonatomic, weak) CLMController *controller;

- (void)loadCustomSource:(NSString *)address;
- (void)loadLocalFile:(NSString *)filePath;

@end
