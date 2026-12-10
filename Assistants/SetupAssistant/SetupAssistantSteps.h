/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import <KeyboardManager.h>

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

/* Language of the new account and keyboard layout of the computer.  The
 * layout is put on the X server as soon as it is picked, so the account
 * page is typed with it; both are saved once the account exists. */
@interface SALanguageKeyboardStep : NSObject <GSAssistantStepProtocol, NSTextFieldDelegate>
{
    NSView *_stepView;
    NSPopUpButton *_languagePopUp;
    NSPopUpButton *_keyboardPopUp;
    NSTextField *_statusLabel;
    KeyboardManager *_keyboard;
    GSAccountCreationStep *_creationStep;
    GSAssistantWindow *_assistantWindow;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
@property (readonly, nonatomic) NSView *stepView;
@property (assign, nonatomic) GSAssistantWindow *assistantWindow;
- (instancetype)initWithAccountCreationStep:(GSAccountCreationStep *)creationStep;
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

