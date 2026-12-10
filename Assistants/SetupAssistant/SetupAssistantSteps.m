/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SetupAssistantSteps.h"
#import <GSAssistantFramework.h>
#import <AppearanceMetrics.h>

/* The assistant card is 378 points wide; labels end 8 points before the
 * controls, as on the other assistants' pages. */
static const CGFloat kSAPageWidth = 378.0;
static const CGFloat kSALabelWidth = 110.0;
static const CGFloat kSAControlX = 110.0 + METRICS_SPACE_8;
static const CGFloat kSARowGap = 12.0;

#pragma mark - SAWelcomeStep

@implementation SAWelcomeStep

@synthesize stepTitle, stepDescription, assistantWindow;

- (instancetype)init {
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Welcome", @"");
        /* The whole welcome is one block of text in the card; repeating it
         * in a second, differently styled label only said the same twice. */
        self.stepDescription = [NSString stringWithFormat:@"%@\n\n%@",
            NSLocalizedString(@"This assistant creates the first account on this computer. "
                              "You will use it to log in and to administer the computer.", @""),
            NSLocalizedString(@"Click Continue to begin.", @"")];
        [self setupView];
    }
    return self;
}

- (void)dealloc {
    [_stepView release];
    [_containerView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupView {
    // The page has no controls of its own
    _containerView = [[NSView alloc] initWithFrame:NSZeroRect];
}

- (NSView *)stepView {
    return _containerView;
}

- (BOOL)canContinue {
    return YES;
}

@end

#pragma mark - SAUserAccountStep

@implementation SAUserAccountStep

@synthesize stepTitle, stepDescription, assistantWindow;

- (instancetype)init {
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"User Account", @"");
        self.stepDescription = NSLocalizedString(@"Enter your name, an account name and a password.", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc {
    [_usernameField release];
    [_fullNameField release];
    [_passwordField release];
    [_confirmPasswordField release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (id)fieldOfClass:(Class)fieldClass label:(NSString *)title y:(CGFloat)y {
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, y - 3, kSALabelWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [label setStringValue:title];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:NSRightTextAlignment];
    [_stepView addSubview:label];

    NSTextField *field = [[fieldClass alloc] initWithFrame:NSMakeRect(kSAControlX, y, kSAPageWidth - kSAControlX, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    /* Checked on every keystroke, so Continue and the hint below follow
     * the typing and not only leaving a field. */
    [field setDelegate:self];
    [_stepView addSubview:field];
    return field;
}

- (void)setupView {
    /* Four rows on the card, then three lines reserved for the hint (the
     * account name rule takes three), so it appears without moving the
     * form. */
    const CGFloat rowHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    const CGFloat hintHeight = 48.0;
    const CGFloat height = 4 * rowHeight + 3 * kSARowGap + METRICS_SPACE_8 + hintHeight;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kSAPageWidth, height)];

    CGFloat y = height - rowHeight;
    _fullNameField = [self fieldOfClass:[NSTextField class] label:NSLocalizedString(@"Full Name:", @"") y:y];
    y -= rowHeight + kSARowGap;
    _usernameField = [self fieldOfClass:[NSTextField class] label:NSLocalizedString(@"Account Name:", @"") y:y];
    y -= rowHeight + kSARowGap;
    _passwordField = [self fieldOfClass:[NSSecureTextField class] label:NSLocalizedString(@"Password:", @"") y:y];
    y -= rowHeight + kSARowGap;
    _confirmPasswordField = [self fieldOfClass:[NSSecureTextField class] label:NSLocalizedString(@"Verify:", @"") y:y];

    _statusLabel = [[[NSTextField alloc] initWithFrame:NSMakeRect(kSAControlX, 0, kSAPageWidth - kSAControlX, hintHeight)] autorelease];
    [_statusLabel setStringValue:@""];
    [_statusLabel setBezeled:NO];
    [_statusLabel setDrawsBackground:NO];
    [_statusLabel setEditable:NO];
    [_statusLabel setSelectable:NO];
    [_statusLabel setFont:[NSFont systemFontOfSize:11]];
    [[_statusLabel cell] setWraps:YES];
    [_stepView addSubview:_statusLabel];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    [self updateStatusLabel];
    if (self.assistantWindow) {
        [self.assistantWindow updateNavigationButtons];
    }
}

/* Only says what is wrong with what has been typed; empty fields are
 * simply not done yet. */
- (void)updateStatusLabel {
    NSString *username = [[_usernameField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *password = [_passwordField stringValue];
    NSString *confirmPassword = [_confirmPasswordField stringValue];

    NSString *problem = @"";
    if ([username length] > 0 && ![self isValidUsername:username]) {
        problem = NSLocalizedString(@"Use only lowercase letters, digits and underscores for the account name, starting with a letter.", @"");
    } else if ([confirmPassword length] > 0 && ![password isEqualToString:confirmPassword]) {
        problem = NSLocalizedString(@"The passwords do not match.", @"");
    }
    [_statusLabel setStringValue:problem];
    [_statusLabel setTextColor:[NSColor systemRedColor]];
}

- (BOOL)isValidUsername:(NSString *)username {
    if ([username length] == 0) {
        return NO;
    }
    NSCharacterSet *first = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz"];
    NSCharacterSet *rest = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789_"];
    if (![first characterIsMember:[username characterAtIndex:0]]) {
        return NO;
    }
    return [rest isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:username]];
}

- (NSView *)stepView {
    return _stepView;
}

- (BOOL)canContinue {
    NSString *fullName = [[_fullNameField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *username = [[_usernameField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *password = [_passwordField stringValue];

    /* The account administers the computer, so it needs a password. */
    return [fullName length] > 0 &&
           [self isValidUsername:username] &&
           [password length] > 0 &&
           [password isEqualToString:[_confirmPasswordField stringValue]];
}

- (NSString *)username {
    return [_usernameField stringValue];
}

- (NSString *)fullName {
    return [_fullNameField stringValue];
}

- (NSString *)password {
    return [_passwordField stringValue];
}

@end
