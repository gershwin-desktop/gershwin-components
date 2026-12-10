/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// SystemSetupSteps.m
// System Setup Assistant - Custom Step Classes
//

#import "SystemSetupSteps.h"
#import <AppearanceMetrics.h>

/* The assistant card is 378 points wide; labels end 8 points before the
 * controls, as on the other assistants' pages. */
static const CGFloat SSPageWidth = 378.0;
static const CGFloat SSLabelWidth = 110.0;
static const CGFloat SSControlX = 110.0 + METRICS_SPACE_8;
static const CGFloat SSRowGap = 12.0;

@implementation SSUserInfoStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"[SSUserInfoStep] init");
        self.stepTitle = NSLocalizedString(@"User Information", @"");
        self.stepDescription = NSLocalizedString(@"Enter your name, an account name and a password.", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"[SSUserInfoStep] dealloc");
    [_confirmPasswordField release];
    [_passwordField release];
    [_usernameField release];
    [_fullNameField release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (NSTextField *)labelWithTitle:(NSString *)title y:(CGFloat)y
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(0, y - 3, SSLabelWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [label setStringValue:title];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:NSRightTextAlignment];
    [_stepView addSubview:label];
    return [label autorelease];
}

- (id)fieldOfClass:(Class)fieldClass y:(CGFloat)y
{
    NSTextField *field = [[fieldClass alloc] initWithFrame:NSMakeRect(SSControlX, y, SSPageWidth - SSControlX, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [field setTarget:self];
    [field setAction:@selector(fieldChanged:)];
    [_stepView addSubview:field];
    return field;
}

- (void)setupView
{
    /* Four rows on the assistant card, labels right-aligned against the
     * fields, the first row at the top of the view. */
    const CGFloat rowStep = METRICS_TEXT_INPUT_FIELD_HEIGHT + SSRowGap;
    const CGFloat height = 4 * METRICS_TEXT_INPUT_FIELD_HEIGHT + 3 * SSRowGap;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, SSPageWidth, height)];

    CGFloat y = height - METRICS_TEXT_INPUT_FIELD_HEIGHT;
    [self labelWithTitle:NSLocalizedString(@"Full Name:", @"") y:y];
    _fullNameField = [self fieldOfClass:[NSTextField class] y:y];

    y -= rowStep;
    [self labelWithTitle:NSLocalizedString(@"Account Name:", @"") y:y];
    _usernameField = [self fieldOfClass:[NSTextField class] y:y];

    y -= rowStep;
    [self labelWithTitle:NSLocalizedString(@"Password:", @"") y:y];
    _passwordField = [self fieldOfClass:[NSSecureTextField class] y:y];

    y -= rowStep;
    [self labelWithTitle:NSLocalizedString(@"Verify:", @"") y:y];
    _confirmPasswordField = [self fieldOfClass:[NSSecureTextField class] y:y];
}

- (void)fieldChanged:(id)sender
{
    NSDebugLLog(@"gwcomp", @"[SSUserInfoStep] fieldChanged:%@", sender);
    // Request navigation button update when fields change
    [self requestNavigationUpdate];
}

- (void)requestNavigationUpdate
{
    NSWindow *window = [[self stepView] window];
    if (!window) {
        window = [NSApp keyWindow];
    }
    NSWindowController *wc = [window windowController];
    if ([wc isKindOfClass:[GSAssistantWindow class]]) {
        GSAssistantWindow *assistantWindow = (GSAssistantWindow *)wc;
        [assistantWindow updateNavigationButtons];
    }
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    NSString *fullName = [[_fullNameField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *username = [[_usernameField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *password = [_passwordField stringValue];
    NSString *confirmPassword = [_confirmPasswordField stringValue];

    // All fields must be filled and passwords must match
    BOOL ok = ([fullName length] > 0 &&
               [username length] > 0 &&
               [password length] > 0 &&
               [confirmPassword length] > 0 &&
               [password isEqualToString:confirmPassword]);
    NSDebugLLog(@"gwcomp", @"[SSUserInfoStep] canContinue -> %@", ok ? @"YES" : @"NO");
    return ok;
}

- (NSString *)username
{
    return [_usernameField stringValue];
}

- (NSString *)fullName
{
    return [_fullNameField stringValue];
}

- (NSString *)password
{
    return [_passwordField stringValue];
}

@end

@implementation SSPreferencesStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"[SSPreferencesStep] init");
        self.stepTitle = NSLocalizedString(@"System Preferences", @"");
        self.stepDescription = NSLocalizedString(@"Configure system preferences", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"[SSPreferencesStep] dealloc");
    [_timezonePopup release];
    [_enableLocationCheckbox release];
    [_enableUpdateCheckbox release];
    [_enableFirewallCheckbox release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupView
{
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 354, 204)];

    // Enable Firewall checkbox with standard spacing
    _enableFirewallCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(24, 164, 306, 18)];
    [_enableFirewallCheckbox setButtonType:NSSwitchButton];
    [_enableFirewallCheckbox setTitle:@"Enable Firewall"];
    [_enableFirewallCheckbox setState:NSOnState]; // Default to enabled
    [_stepView addSubview:_enableFirewallCheckbox];

    // Enable Automatic Updates checkbox with standard spacing  
    _enableUpdateCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(24, 140, 306, 18)];
    [_enableUpdateCheckbox setButtonType:NSSwitchButton];
    [_enableUpdateCheckbox setTitle:@"Enable Automatic Updates"];
    [_enableUpdateCheckbox setState:NSOnState]; // Default to enabled
    [_stepView addSubview:_enableUpdateCheckbox];

    // Enable Location Services checkbox with standard spacing
    _enableLocationCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(24, 116, 306, 18)];
    [_enableLocationCheckbox setButtonType:NSSwitchButton];
    [_enableLocationCheckbox setTitle:@"Enable Location Services"];
    [_enableLocationCheckbox setState:NSOffState]; // Default to disabled
    [_stepView addSubview:_enableLocationCheckbox];

    // Timezone selection with standard spacing
    NSTextField *timezoneLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(24, 84, 100, 16)];
    [timezoneLabel setStringValue:NSLocalizedString(@"Timezone:", @"")];
    [timezoneLabel setBezeled:NO];
    [timezoneLabel setDrawsBackground:NO];
    [timezoneLabel setEditable:NO];
    [timezoneLabel setSelectable:NO];
    [_stepView addSubview:timezoneLabel];
    [timezoneLabel release];

    _timezonePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(134, 80, 196, 24)];
    [_timezonePopup addItemsWithTitles:@[@"America/New_York", @"America/Chicago",
                                        @"America/Denver", @"America/Los_Angeles",
                                        @"Europe/London", @"Europe/Paris",
                                        @"Asia/Tokyo", @"Australia/Sydney"]];
    [_stepView addSubview:_timezonePopup];
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    // Always can continue from preferences step - all selections are optional with defaults
    return YES;
}

- (BOOL)enableFirewall
{
    return ([_enableFirewallCheckbox state] == NSOnState);
}

- (BOOL)enableAutomaticUpdates
{
    return ([_enableUpdateCheckbox state] == NSOnState);
}

- (BOOL)enableLocationServices
{
    return ([_enableLocationCheckbox state] == NSOnState);
}

- (NSString *)selectedTimezone
{
    return [_timezonePopup titleOfSelectedItem];
}

@end
