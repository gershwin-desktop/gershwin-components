/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The first-run assistant: a greeting in many languages, the language and
 * keyboard, a password for the account and Remote Login, then the changes
 * are made at once with one request for the administrator password, and
 * a closing page.
 *
 * The pages are steps of the assistant framework's installer layout; the
 * greeting and the closing page fill the whole window above the buttons. */

#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>

/* What the pages chose, and what the computer was like when they opened. */
@interface SASettings : NSObject
@property (copy, nonatomic) NSString *accountName;
@property (copy, nonatomic) NSString *accountDisplayName;
@property (assign, nonatomic) BOOL accountHasNoPassword;
@property (assign, nonatomic) BOOL remoteLoginRunning;

@property (copy, nonatomic) NSArray *languages;      /* nil: unchanged */
@property (copy, nonatomic) NSString *keyboardLayout;   /* nil: unchanged */
@property (copy, nonatomic) NSString *keyboardVariant;
/* The keyboard chosen on the page, changed or not, and whether it has
 * Command keys; commandKeyboard is nil when neither changed. */
@property (copy, nonatomic) NSString *currentKeyboardLayout;
@property (copy, nonatomic) NSNumber *commandKeyboard;
@property (copy, nonatomic) NSString *timeZone;         /* nil: unchanged */
@property (copy, nonatomic) NSString *password;         /* nil: skipped */
@property (assign, nonatomic) BOOL turnOffRemoteLogin;
@end

/* The Keyboard pane's defaults domain. */
extern NSString *const SAKeyboardDomain;

/* A page of the assistant. Its view is made the first time the window
 * asks for it, at the size the installer layout gives it. */
@interface SAStep : GSAssistantStep
@property (strong, nonatomic) SASettings *settings;
/* Each page's own title. */
- (instancetype)initWithSettings:(SASettings *)settings;
- (instancetype)initWithTitle:(NSString *)title settings:(SASettings *)settings;
/* The body, made to fit the frame. */
- (NSView *)makeViewWithFrame:(NSRect)frame;
/* What the page allows; the window asks canContinue and canGoBack, which
 * also say NO while the page's settings are being saved. */
- (BOOL)pageCanContinue;
- (BOOL)pageCanGoBack;
/* Continue saves the page's settings: first what the account keeps for
 * itself, then the root run's part of them (nil for none), which the
 * page is told of when it went through. */
- (void)saveOwnSettings;
- (NSDictionary *)rootRequest;
- (void)settingsSaved;
@end

@interface SAWelcomeStep : SAStep
@end

@interface SALanguageStep : SAStep
@end

@interface SATimeZoneStep : SAStep <NSComboBoxDelegate>
/* NO where the system has no list of zones. */
- (BOOL)hasZones;
@end

@interface SAPasswordStep : SAStep <NSTextFieldDelegate>
@end

@interface SARemoteLoginStep : SAStep
@end

@interface SAThankYouStep : SAStep
@end
