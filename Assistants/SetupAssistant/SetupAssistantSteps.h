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
 * It has a window of its own instead of the framework's installer layout:
 * a page title with a picture beside it and Back and Continue at the
 * bottom, the way a computer greeted its owner the first time it was
 * switched on, not the list of steps of an installer. */

#import <AppKit/AppKit.h>

@class SAWindowController;

/* What the pages chose, and what the computer was like when they opened. */
@interface SASettings : NSObject
@property (copy, nonatomic) NSString *accountName;
@property (copy, nonatomic) NSString *accountDisplayName;
@property (assign, nonatomic) BOOL accountHasNoPassword;
@property (assign, nonatomic) BOOL remoteLoginRunning;

@property (copy, nonatomic) NSArray *languages;      /* nil: unchanged */
@property (copy, nonatomic) NSString *languageTitle;
@property (copy, nonatomic) NSString *keyboardLayout;   /* nil: unchanged */
@property (copy, nonatomic) NSString *keyboardVariant;
@property (copy, nonatomic) NSString *password;         /* nil: skipped */
@property (assign, nonatomic) BOOL turnOffRemoteLogin;

@property (copy, nonatomic) NSSet *doneSteps;
@property (copy, nonatomic) NSString *failure;

/* The request for the root run, or nil when none of it needs root. */
- (NSDictionary *)rootRequest;
@end

@interface SAPage : NSObject
@property (weak, nonatomic) SAWindowController *controller;
@property (strong, nonatomic) SASettings *settings;
@property (copy, nonatomic) NSString *title;
@property (strong, nonatomic) NSImage *picture;
/* The body, made to fit the frame the window gives it. */
- (NSView *)viewWithFrame:(NSRect)frame;
/* NO when the page has nothing to ask on this computer. */
- (BOOL)isNeeded;
/* The page fills the whole window above the buttons, without title and
 * picture. */
- (BOOL)fillsWindow;
- (BOOL)canContinue;
- (BOOL)canGoBack;
- (NSString *)continueTitle;
- (void)pageDidAppear;
/* Asked when Continue is clicked; NO keeps the page. */
- (BOOL)pageShouldContinue;
@end

@interface SAWelcomePage : SAPage
@end

@interface SALanguagePage : SAPage <NSTextFieldDelegate>
@end

@interface SAPasswordPage : SAPage <NSTextFieldDelegate>
@end

@interface SARemoteLoginPage : SAPage
@end

@interface SAApplyPage : SAPage
@end

@interface SAThankYouPage : SAPage
@end

@interface SAWindowController : NSObject <NSWindowDelegate>
@property (readonly, nonatomic) NSWindow *window;
- (instancetype)initWithPages:(NSArray *)pages settings:(SASettings *)settings;
- (void)show;
- (void)goForward;
- (void)updateButtons;
/* Asks before leaving a page that has not finished; YES to quit. */
- (BOOL)confirmQuit;
/* Called when the assistant ends, by the last page or by quitting. */
@property (copy, nonatomic) void (^finished)(void);
@end
