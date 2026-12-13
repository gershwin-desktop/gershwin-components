/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// DRINextBSDOptionsStep.h
// Debian Runtime Installer - what the NextBSD setup downloads, and options
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>

@interface DRINextBSDOptionsStep : NSObject <GSAssistantStepProtocol>
{
  NSString *_rootPath;
  NSString *_rootError;
  BOOL _hasRoot;
  NSView *_stepView;
  NSTextField *_summary;
  NSButton *_firefoxCheckbox;
}

- (NSString *)rootPath;
- (BOOL)installsFirefox;

@end
