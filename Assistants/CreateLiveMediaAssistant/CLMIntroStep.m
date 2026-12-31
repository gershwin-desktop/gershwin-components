/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMIntroStep.m
// Create Live Media Assistant - Introduction Step
//

#import "CLMIntroStep.h"

@implementation CLMIntroStep

- (id)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"CLMIntroStep: init");
        [self setupView];
    }
    return self;
}

- (void)setupView
{
    NSDebugLLog(@"gwcomp", @"CLMIntroStep: setupView");
    
    // Match installer card inner area (approx 354x204)
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 354, 204)];
    
    // Inside-card welcome/info content (titles are handled by the framework outside the card)
    NSTextField *welcomeLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 150, 322, 36)];
    [welcomeLabel setStringValue:NSLocalizedString(@"This assistant will help you create bootable Live media from ISO images.", @"Intro welcome message")];
    [welcomeLabel setFont:[NSFont systemFontOfSize:12]];
    [welcomeLabel setAlignment:NSCenterTextAlignment];
    [welcomeLabel setBezeled:NO];
    [welcomeLabel setDrawsBackground:NO];
    [welcomeLabel setEditable:NO];
    [welcomeLabel setSelectable:NO];
    [[welcomeLabel cell] setWraps:YES];
    [_stepView addSubview:welcomeLabel];
    
    // Feature bullets
    NSTextField *features = [[NSTextField alloc] initWithFrame:NSMakeRect(24, 56, 306, 88)];
    [features setStringValue:NSLocalizedString(@"• Download images from GitHub releases\n• Use local ISO/IMG files\n• Write directly to USB or removable media\n• Verifies required disk space", @"Feature list")];
    [features setFont:[NSFont systemFontOfSize:11]];
    [features setBezeled:NO];
    [features setDrawsBackground:NO];
    [features setEditable:NO];
    [features setSelectable:NO];
    [[features cell] setWraps:YES];
    [_stepView addSubview:features];
    
    // Subtle warning
    NSTextField *warningLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 12, 322, 28)];
    [warningLabel setStringValue:NSLocalizedString(@"All data on the selected destination disk will be erased.", @"Warning message")];
    [warningLabel setFont:[NSFont boldSystemFontOfSize:10]];
    [warningLabel setAlignment:NSCenterTextAlignment];
    [warningLabel setBezeled:NO];
    [warningLabel setDrawsBackground:NO];
    [warningLabel setEditable:NO];
    [warningLabel setSelectable:NO];
    [_stepView addSubview:warningLabel];
}

#pragma mark - GSAssistantStepProtocol

- (NSString *)stepTitle
{
    return NSLocalizedString(@"Create Live Media", @"Step title");
}

- (NSString *)stepDescription  
{
    return NSLocalizedString(@"Welcome to the Live Media Creator", @"Step description");
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    return YES;
}

- (void)stepWillAppear
{
    NSDebugLLog(@"gwcomp", @"CLMIntroStep: stepWillAppear");
}

- (void)stepDidAppear
{
    NSDebugLLog(@"gwcomp", @"CLMIntroStep: stepDidAppear");
}

- (void)stepWillDisappear
{
    NSDebugLLog(@"gwcomp", @"CLMIntroStep: stepWillDisappear");
}

@end
