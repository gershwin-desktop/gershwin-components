/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// DRIConfirmationStep.h
// Install Devuan Runtime - Confirmation Step
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>

@interface DRIConfirmationStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_contentView;
    NSTextView *_summaryView;
}

- (void)setSelectedImageURL:(NSString *)url;
- (void)setSelectedImageName:(NSString *)name;
- (void)setSelectedImageSize:(long long)size;

@end
