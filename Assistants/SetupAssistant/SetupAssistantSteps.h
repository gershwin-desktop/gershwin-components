/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>

@class GSAssistantWindow;

@interface SAWelcomeStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSView *_containerView;
    GSAssistantWindow *_assistantWindow;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
@property (readonly, nonatomic) NSView *stepView;
@property (assign, nonatomic) GSAssistantWindow *assistantWindow;
@end

@interface SAUserAccountStep : NSObject <GSAssistantStepProtocol, GSAccountDetails, NSTextFieldDelegate>
{
    NSView *_stepView;
    NSTextField *_usernameField;
    NSTextField *_fullNameField;
    NSSecureTextField *_passwordField;
    NSSecureTextField *_confirmPasswordField;
    NSTextField *_statusLabel;
    GSAssistantWindow *_assistantWindow;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
@property (readonly, nonatomic) NSView *stepView;
@property (assign, nonatomic) GSAssistantWindow *assistantWindow;
- (NSString *)username;
- (NSString *)fullName;
- (NSString *)password;
@end

