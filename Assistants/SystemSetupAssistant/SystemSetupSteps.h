/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// SystemSetupSteps.h
// System Setup Assistant - Custom Step Classes
//

#import <Foundation/Foundation.h>
#import "GSAssistantFramework.h"

// User Information Step
@interface SSUserInfoStep : NSObject <GSAssistantStepProtocol, GSAccountDetails, NSTextFieldDelegate>
{
    NSView *_stepView;
    NSTextField *_usernameField;
    NSTextField *_fullNameField;
    NSSecureTextField *_passwordField;
    NSSecureTextField *_confirmPasswordField;
}

@property (readonly, nonatomic) NSView *stepView;
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;

- (NSString *)username;
- (NSString *)fullName;
- (NSString *)password;

@end
