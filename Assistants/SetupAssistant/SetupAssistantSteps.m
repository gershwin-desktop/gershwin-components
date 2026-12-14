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
            NSLocalizedString(@"This assistant sets the language and the keyboard layout and creates "
                              @"the first account on this computer. You will use the account to log in "
                              @"and to administer the computer.", @""),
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

#pragma mark - SALanguageKeyboardStep

/* The language code of a locale such as de_DE.UTF-8. */
static NSString *SALanguageCode(NSString *locale)
{
    return [[locale componentsSeparatedByString:@"_"] objectAtIndex:0];
}

@implementation SALanguageKeyboardStep

@synthesize stepTitle, stepDescription, assistantWindow;

- (instancetype)initWithAccountCreationStep:(GSAccountCreationStep *)creationStep {
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Language and Keyboard", @"");
        self.stepDescription = NSLocalizedString(@"Choose the language of your account and the keyboard layout of this computer.", @"");
        _creationStep = creationStep;
        _keyboard = [[KeyboardManager alloc] init];
        /* The layout the login window would use now, so that Continue
         * without a change keeps it. */
        [_keyboard detectKeyboardWithPasswd:NULL];
        [self setupView];
        [self languageChanged:nil];
        [self keyboardChanged:nil];
    }
    return self;
}

- (void)dealloc {
    [_stepView release];
    [_languagePopUp release];
    [_keyboardPopUp release];
    [_keyboard release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (NSTextField *)labelWithTitle:(NSString *)title y:(CGFloat)y {
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, y + 1, kSALabelWidth, 17)] autorelease];
    [label setStringValue:title];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:NSRightTextAlignment];
    [_stepView addSubview:label];
    return label;
}

- (NSPopUpButton *)popUpWithLabel:(NSString *)title y:(CGFloat)y action:(SEL)action {
    [self labelWithTitle:title y:y];
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(kSAControlX, y, kSAPageWidth - kSAControlX, METRICS_BUTTON_HEIGHT) pullsDown:NO];
    [popUp setTarget:self];
    [popUp setAction:action];
    [_stepView addSubview:popUp];
    return popUp;
}

/* Only languages the controls of every application are translated into,
 * and that the login window can set up a locale for. */
- (void)fillLanguages {
    NSArray *translated = [[NSBundle bundleForClass:[NSApplication class]] localizations];
    NSLocale *english = [[[NSLocale alloc] initWithLocaleIdentifier:@"en"] autorelease];
    NSDictionary *locales = [KeyboardManager localesByLayout];
    NSMutableDictionary *localeByLanguage = [NSMutableDictionary dictionary];
    /* Sorted, so a language with several keyboards always gets the same
     * locale. */
    for (NSString *layout in [[locales allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *code = SALanguageCode([locales objectForKey:layout]);
        NSString *name = [english displayNameForKey:NSLocaleLanguageCode value:code];
        if (name != nil && [translated containsObject:name] && [localeByLanguage objectForKey:name] == nil) {
            [localeByLanguage setObject:[locales objectForKey:layout] forKey:name];
        }
    }

    /* The interface font has Latin letters only; other scripts would show
     * as question marks. */
    NSCharacterSet *latin = [NSCharacterSet characterSetWithRange:NSMakeRange(0, 0x250)];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *name in localeByLanguage) {
        NSString *code = SALanguageCode([localeByLanguage objectForKey:name]);
        NSLocale *own = [[[NSLocale alloc] initWithLocaleIdentifier:code] autorelease];
        /* Each language under its own name, so it can be found by someone
         * who does not read the current one. */
        NSString *title = [own displayNameForKey:NSLocaleLanguageCode value:code];
        if (![latin isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:title]]) {
            title = [[NSLocale currentLocale] displayNameForKey:NSLocaleLanguageCode value:code];
        }
        title = [[[title substringToIndex:1] uppercaseString] stringByAppendingString:[title substringFromIndex:1]];
        [items addObject:@{@"title": title, @"name": name, @"locale": [localeByLanguage objectForKey:name]}];
    }
    [items sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"title" ascending:YES]]];

    NSArray *current = [[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"];
    NSString *preferred = [current count] > 0 ? [current objectAtIndex:0] : @"English";
    for (NSDictionary *item in items) {
        [_languagePopUp addItemWithTitle:[item objectForKey:@"title"]];
        [[_languagePopUp lastItem] setRepresentedObject:item];
        if ([[item objectForKey:@"name"] isEqualToString:preferred]) {
            [_languagePopUp selectItem:[_languagePopUp lastItem]];
        }
    }
}

/* The layouts whose language the login window knows, named after the
 * language and country they are made for. */
- (void)fillKeyboards {
    NSDictionary *locales = [KeyboardManager localesByLayout];
    NSLocale *current = [NSLocale currentLocale];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *layout in locales) {
        NSString *identifier = [[[locales objectForKey:layout] componentsSeparatedByString:@"."] objectAtIndex:0];
        NSString *title = [current displayNameForKey:NSLocaleIdentifier value:identifier];
        [items addObject:@{@"title": title ? title : layout, @"layout": layout}];
    }
    [items sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"title" ascending:YES]]];
    for (NSDictionary *item in items) {
        [_keyboardPopUp addItemWithTitle:[item objectForKey:@"title"]];
        [[_keyboardPopUp lastItem] setRepresentedObject:[item objectForKey:@"layout"]];
    }
    NSInteger index = [_keyboardPopUp indexOfItemWithRepresentedObject:[_keyboard layout]];
    if (index < 0) {
        /* A layout configured outside this list stays the choice. */
        [_keyboardPopUp addItemWithTitle:[_keyboard layout]];
        [[_keyboardPopUp lastItem] setRepresentedObject:[_keyboard layout]];
        index = [_keyboardPopUp numberOfItems] - 1;
    }
    [_keyboardPopUp selectItemAtIndex:index];
}

- (void)setupView {
    const CGFloat rowHeight = METRICS_BUTTON_HEIGHT;
    const CGFloat fieldHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    const CGFloat height = 2 * rowHeight + fieldHeight + 2 * kSARowGap + METRICS_SPACE_8 + 16;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kSAPageWidth, height)];

    CGFloat y = height - rowHeight;
    _languagePopUp = [self popUpWithLabel:NSLocalizedString(@"Language:", @"") y:y action:@selector(languageChanged:)];
    [self fillLanguages];
    y -= rowHeight + kSARowGap;
    _keyboardPopUp = [self popUpWithLabel:NSLocalizedString(@"Keyboard:", @"") y:y action:@selector(keyboardChanged:)];
    [self fillKeyboards];
    y -= fieldHeight + kSARowGap;

    /* Somewhere to try the layout before typing a password with it. */
    [self labelWithTitle:NSLocalizedString(@"Try It:", @"") y:y - 3];
    NSTextField *tryField = [[[NSTextField alloc] initWithFrame:NSMakeRect(kSAControlX, y, kSAPageWidth - kSAControlX, fieldHeight)] autorelease];
    [_stepView addSubview:tryField];

    _statusLabel = [[[NSTextField alloc] initWithFrame:NSMakeRect(kSAControlX, 0, kSAPageWidth - kSAControlX, 16)] autorelease];
    [_statusLabel setStringValue:@""];
    [_statusLabel setBezeled:NO];
    [_statusLabel setDrawsBackground:NO];
    [_statusLabel setEditable:NO];
    [_statusLabel setSelectable:NO];
    [_statusLabel setFont:[NSFont systemFontOfSize:11]];
    [_statusLabel setTextColor:[NSColor systemRedColor]];
    [_stepView addSubview:_statusLabel];
}

/* The keyboard's locale when it is for the chosen language, so English
 * with a US keyboard is en_US; otherwise the language's own. */
- (void)applyLocale {
    NSString *locale = [[[_languagePopUp selectedItem] representedObject] objectForKey:@"locale"];
    NSString *keyboardLocale = [[KeyboardManager localesByLayout] objectForKey:[_keyboard layout]];
    if (keyboardLocale != nil && [SALanguageCode(keyboardLocale) isEqualToString:SALanguageCode(locale)]) {
        locale = keyboardLocale;
    }
    /* The commands the assistant runs from now on speak it too. */
    [_keyboard applyUserLanguage:locale];
}

- (void)languageChanged:(id)sender {
    NSString *name = [[[_languagePopUp selectedItem] representedObject] objectForKey:@"name"];
    /* English stays behind the choice for text that is not translated. */
    _creationStep.languages = [name isEqualToString:@"English"] ? @[name] : @[name, @"English"];
    [self applyLocale];
}

- (void)keyboardChanged:(id)sender {
    NSString *layout = [[_keyboardPopUp selectedItem] representedObject];
    if ([_keyboard applyLayout:layout variant:@""]) {
        [_statusLabel setStringValue:@""];
    } else {
        [_statusLabel setStringValue:NSLocalizedString(@"This layout could not be loaded.", @"")];
    }
    _creationStep.keyboardLayout = [_keyboard layout];
    _creationStep.keyboardVariant = [_keyboard variant];
    [self applyLocale];
}

- (NSView *)stepView {
    return _stepView;
}

- (BOOL)canContinue {
    return [_languagePopUp selectedItem] != nil;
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
