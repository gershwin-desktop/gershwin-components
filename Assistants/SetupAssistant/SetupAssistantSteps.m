/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SetupAssistantSteps.h"
#import "SAWelcomeRules.h"
#import <KeyboardManager.h>
#import <AppearanceMetrics.h>

/* The window: the picture sits at the top left, the page title and body to
 * its right, and the buttons below a separator line, as on the pages of
 * the classic first-run assistant. */
static const CGFloat kSAWindowWidth = 620.0;
static const CGFloat kSAWindowHeight = 440.0;
static const CGFloat kSAPictureSide = 128.0;
static const CGFloat kSAMargin = 24.0;
static const CGFloat kSABodyLeft = kSAMargin + kSAPictureSide + kSAMargin;
static const CGFloat kSATitleHeight = 30.0;
static const CGFloat kSAFooterHeight = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
static const CGFloat kSAButtonWidth = 100.0;
/* Labels before the fields end 8 points before them. */
static const CGFloat kSALabelWidth = 100.0;
static const CGFloat kSARowGap = 12.0;

#pragma mark - Building blocks

static NSTextField *SALabel(NSString *text, NSFont *font)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [label setStringValue:text];
    [label setFont:font];
    [label setBezeled:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [[label cell] setWraps:YES];
    return label;
}

/* The height a wrapping label needs at a width. Laid out with the text
 * system, since a text field cell measures its text as one line. The
 * cell draws its text inset by a few points on each side. */
static CGFloat SATextHeight(NSTextField *label, CGFloat width)
{
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:[label stringValue]
                                                        attributes:@{NSFontAttributeName: [label font]}];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(width - 4.0, 1.0e6)];
    [container setLineFragmentPadding:2.0];
    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    [layout glyphRangeForTextContainer:container];
    return ceil(NSHeight([layout usedRectForTextContainer:container])) + 4.0;
}

/* Places a wrapping label at the top of what is left of the page and
 * returns the y below it. */
static CGFloat SAAddText(NSView *view, NSTextField *label, CGFloat x, CGFloat top, CGFloat width)
{
    CGFloat height = SATextHeight(label, width);
    [label setFrame:NSMakeRect(x, top - height, width, height)];
    [view addSubview:label];
    return top - height;
}

static NSImage *SAPicture(NSString *name)
{
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"png"];
    NSImage *image = path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
    [image setSize:NSMakeSize(kSAPictureSide, kSAPictureSide)];
    return image;
}

/* The soft light backdrop of the greeting and of the last page. */
@interface SABackdropView : NSView
@end

@implementation SABackdropView
- (void)drawRect:(NSRect)rect
{
    NSGradient *gradient = [[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithCalibratedRed:0.80 green:0.87 blue:0.95 alpha:1.0]
                  endingColor:[NSColor colorWithCalibratedWhite:1.0 alpha:1.0]];
    [gradient drawInRect:[self bounds] angle:90.0];
}
@end

#pragma mark - SASettings

@implementation SASettings

- (NSDictionary *)rootRequest
{
    NSMutableDictionary *request = [NSMutableDictionary dictionary];
    if (self.keyboardLayout != nil) {
        [request setObject:self.keyboardLayout forKey:SARequestKeyboardLayout];
        [request setObject:self.keyboardVariant ? self.keyboardVariant : @"" forKey:SARequestKeyboardVariant];
    }
    if (self.remoteLoginRunning && self.turnOffRemoteLogin) {
        [request setObject:@YES forKey:SARequestTurnOffRemoteLogin];
    }
    if (self.password != nil) {
        [request setObject:self.password forKey:SARequestPassword];
    }
    return [request count] > 0 ? request : nil;
}

@end

#pragma mark - SAPage

@implementation SAPage

- (NSView *)viewWithFrame:(NSRect)frame
{
    return [[NSView alloc] initWithFrame:frame];
}

- (BOOL)isNeeded
{
    return YES;
}

- (BOOL)fillsWindow
{
    return NO;
}

- (BOOL)canContinue
{
    return YES;
}

- (BOOL)canGoBack
{
    return YES;
}

- (NSString *)continueTitle
{
    return NSLocalizedString(@"Continue", @"");
}

- (void)pageDidAppear
{
}

- (BOOL)pageShouldContinue
{
    return YES;
}

@end

#pragma mark - SAWelcomePage

/* "Welcome" in one language after another, each fading into the next. The
 * interface font has Latin letters only, so the greetings keep to them. */
@interface SAGreetingView : SABackdropView
@end

@implementation SAGreetingView
{
    NSArray *_greetings;
    NSTimer *_timer;
    NSTimeInterval _start;
}

static const NSTimeInterval kSAGreetingShown = 2.4;
static const NSTimeInterval kSAGreetingFade = 0.8;

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _greetings = @[@"Welcome", @"Willkommen", @"Bienvenue", @"Bienvenido",
                       @"Benvenuto", @"Welkom", @"Välkommen", @"Bem-vindo",
                       @"Velkommen", @"Tervetuloa", @"Witamy", @"Vítejte",
                       @"Hoş geldiniz", @"Selamat datang"];
        _start = [NSDate timeIntervalSinceReferenceDate];
    }
    return self;
}

- (void)viewDidMoveToWindow
{
    [_timer invalidate];
    _timer = nil;
    if ([self window] != nil) {
        _timer = [NSTimer timerWithTimeInterval:1.0 / 30.0
                                         target:self
                                       selector:@selector(tick:)
                                       userInfo:nil
                                        repeats:YES];
        [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSDefaultRunLoopMode];
        [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSModalPanelRunLoopMode];
    }
}

- (void)tick:(NSTimer *)timer
{
    NSTimeInterval cycle = kSAGreetingShown + kSAGreetingFade;
    NSTimeInterval within = fmod([NSDate timeIntervalSinceReferenceDate] - _start, cycle);
    /* Only the fades change the picture. */
    if (within >= kSAGreetingShown || within < 1.0 / 15.0) {
        [self setNeedsDisplay:YES];
    }
}

- (void)drawGreeting:(NSString *)text alpha:(CGFloat)alpha
{
    if (alpha <= 0.0) {
        return;
    }
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont systemFontOfSize:56.0],
        NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:0.16 green:0.27 blue:0.45 alpha:alpha]
    };
    NSSize size = [text sizeWithAttributes:attributes];
    NSRect bounds = [self bounds];
    NSPoint at = NSMakePoint(floor(NSMidX(bounds) - size.width / 2.0),
                             floor(NSMidY(bounds) - size.height / 2.0 + 24.0));
    [text drawAtPoint:at withAttributes:attributes];
}

- (void)drawRect:(NSRect)rect
{
    [super drawRect:rect];
    NSTimeInterval cycle = kSAGreetingShown + kSAGreetingFade;
    NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - _start;
    NSUInteger index = (NSUInteger)(elapsed / cycle) % [_greetings count];
    NSTimeInterval within = fmod(elapsed, cycle);
    CGFloat fade = within <= kSAGreetingShown ? 0.0 : (within - kSAGreetingShown) / kSAGreetingFade;

    [self drawGreeting:[_greetings objectAtIndex:index] alpha:1.0 - fade];
    [self drawGreeting:[_greetings objectAtIndex:(index + 1) % [_greetings count]] alpha:fade];
}

@end

@implementation SAWelcomePage

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Welcome", @"");
    }
    return self;
}

- (BOOL)fillsWindow
{
    return YES;
}

- (BOOL)canGoBack
{
    return NO;
}

- (NSView *)viewWithFrame:(NSRect)frame
{
    SAGreetingView *view = [[SAGreetingView alloc] initWithFrame:frame];
    NSTextField *hint = SALabel(NSLocalizedString(@"Click Continue to set up your computer.", @""),
                                [NSFont systemFontOfSize:13.0]);
    [hint setAlignment:NSCenterTextAlignment];
    [hint setTextColor:[NSColor colorWithCalibratedWhite:0.35 alpha:1.0]];
    SAAddText(view, hint, kSAMargin, NSMidY([view bounds]) - 36.0, NSWidth(frame) - 2 * kSAMargin);
    return view;
}

@end

#pragma mark - SALanguagePage

/* The language code of a locale such as de_DE.UTF-8. */
static NSString *SALanguageCode(NSString *locale)
{
    return [[locale componentsSeparatedByString:@"_"] objectAtIndex:0];
}

@implementation SALanguagePage
{
    NSPopUpButton *_languagePopUp;
    NSPopUpButton *_keyboardPopUp;
    NSTextField *_status;
    KeyboardManager *_keyboard;
    NSString *_initialLanguage;
    NSString *_initialLayout;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Choose Your Language and Keyboard", @"");
        self.picture = SAPicture(@"Keyboard");
        _keyboard = [[KeyboardManager alloc] init];
        /* The layout the computer uses now, so Continue without a change
         * leaves it alone. */
        [_keyboard detectKeyboardWithPasswd:NULL];
        _initialLayout = [[_keyboard layout] copy];
    }
    return self;
}

- (NSPopUpButton *)popUpWithLabel:(NSString *)title in:(NSView *)view y:(CGFloat)y action:(SEL)action
{
    NSTextField *label = SALabel(title, METRICS_FONT_SYSTEM_REGULAR_13);
    [label setAlignment:NSRightTextAlignment];
    [label setFrame:NSMakeRect(0, y + 1, kSALabelWidth, 17)];
    [view addSubview:label];
    CGFloat x = kSALabelWidth + METRICS_SPACE_8;
    NSPopUpButton *popUp = [[NSPopUpButton alloc]
        initWithFrame:NSMakeRect(x, y, NSWidth([view bounds]) - x, METRICS_BUTTON_HEIGHT) pullsDown:NO];
    [popUp setTarget:self];
    [popUp setAction:action];
    [view addSubview:popUp];
    return popUp;
}

/* Only languages the controls of every application are translated into,
 * and that the login window can set up a locale for, each under its own
 * name, so it can be found by someone who does not read the current one. */
- (void)fillLanguages
{
    NSArray *translated = [[NSBundle bundleForClass:[NSApplication class]] localizations];
    NSLocale *english = [[NSLocale alloc] initWithLocaleIdentifier:@"en"];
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

    NSCharacterSet *latin = [NSCharacterSet characterSetWithRange:NSMakeRange(0, 0x250)];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *name in localeByLanguage) {
        NSString *code = SALanguageCode([localeByLanguage objectForKey:name]);
        NSLocale *own = [[NSLocale alloc] initWithLocaleIdentifier:code];
        NSString *title = [own displayNameForKey:NSLocaleLanguageCode value:code];
        /* The interface font has Latin letters only; other scripts would
         * show as question marks. */
        if (title == nil || ![latin isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:title]]) {
            title = [[NSLocale currentLocale] displayNameForKey:NSLocaleLanguageCode value:code];
        }
        if ([title length] == 0) {
            title = name;
        }
        title = [[[title substringToIndex:1] uppercaseString] stringByAppendingString:[title substringFromIndex:1]];
        [items addObject:@{@"title": title, @"name": name, @"locale": [localeByLanguage objectForKey:name]}];
    }
    [items sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"title" ascending:YES]]];

    NSArray *current = [[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"];
    _initialLanguage = [current count] > 0 ? [current objectAtIndex:0] : @"English";
    for (NSDictionary *item in items) {
        [_languagePopUp addItemWithTitle:[item objectForKey:@"title"]];
        [[_languagePopUp lastItem] setRepresentedObject:item];
        if ([[item objectForKey:@"name"] isEqualToString:_initialLanguage]) {
            [_languagePopUp selectItem:[_languagePopUp lastItem]];
        }
    }
}

/* The layouts whose language the login window knows, named after the
 * language and country they are made for. */
- (void)fillKeyboards
{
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
    NSString *layout = [_keyboard layout] ? [_keyboard layout] : @"us";
    NSInteger index = [_keyboardPopUp indexOfItemWithRepresentedObject:layout];
    if (index < 0) {
        /* A layout configured outside this list stays the choice. */
        [_keyboardPopUp addItemWithTitle:layout];
        [[_keyboardPopUp lastItem] setRepresentedObject:layout];
        index = [_keyboardPopUp numberOfItems] - 1;
    }
    [_keyboardPopUp selectItemAtIndex:index];
}

- (NSView *)viewWithFrame:(NSRect)frame
{
    NSView *view = [[NSView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame);
    CGFloat y = SAAddText(view, SALabel(NSLocalizedString(@"Choose the language you want to use, then the layout of your keyboard. Type in the box to try the keyboard.", @""),
                                        METRICS_FONT_SYSTEM_REGULAR_13),
                          0, NSHeight(frame), width);

    y -= METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT;
    _languagePopUp = [self popUpWithLabel:NSLocalizedString(@"Language:", @"") in:view y:y action:@selector(languageChanged:)];
    [self fillLanguages];
    y -= kSARowGap + METRICS_BUTTON_HEIGHT;
    _keyboardPopUp = [self popUpWithLabel:NSLocalizedString(@"Keyboard:", @"") in:view y:y action:@selector(keyboardChanged:)];
    [self fillKeyboards];
    y -= kSARowGap + METRICS_TEXT_INPUT_FIELD_HEIGHT;

    NSTextField *tryLabel = SALabel(NSLocalizedString(@"Try It:", @""), METRICS_FONT_SYSTEM_REGULAR_13);
    [tryLabel setAlignment:NSRightTextAlignment];
    [tryLabel setFrame:NSMakeRect(0, y + 2, kSALabelWidth, 17)];
    [view addSubview:tryLabel];
    CGFloat x = kSALabelWidth + METRICS_SPACE_8;
    NSTextField *tryField = [[NSTextField alloc] initWithFrame:NSMakeRect(x, y, width - x, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [view addSubview:tryField];

    y -= METRICS_SPACE_8 + 16;
    _status = SALabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [_status setTextColor:[NSColor systemRedColor]];
    [_status setFrame:NSMakeRect(x, y, width - x, 16)];
    [view addSubview:_status];

    [self languageChanged:nil];
    return view;
}

/* The keyboard's locale when it is for the chosen language, so English
 * with a US keyboard is en_US; otherwise the language's own. */
- (void)applyLocale
{
    NSString *locale = [[[_languagePopUp selectedItem] representedObject] objectForKey:@"locale"];
    NSString *keyboardLocale = [[KeyboardManager localesByLayout] objectForKey:[_keyboard layout]];
    if (locale == nil) {
        return;
    }
    if (keyboardLocale != nil && [SALanguageCode(keyboardLocale) isEqualToString:SALanguageCode(locale)]) {
        locale = keyboardLocale;
    }
    /* The commands the assistant runs from now on speak it too. */
    [_keyboard applyUserLanguage:locale];
}

- (void)languageChanged:(id)sender
{
    NSDictionary *item = [[_languagePopUp selectedItem] representedObject];
    NSString *name = [item objectForKey:@"name"];
    if (name == nil || [name isEqualToString:_initialLanguage]) {
        self.settings.languages = nil;
        self.settings.languageTitle = nil;
    } else {
        /* English stays behind the choice for text that is not translated. */
        self.settings.languages = [name isEqualToString:@"English"] ? @[name] : @[name, @"English"];
        self.settings.languageTitle = [item objectForKey:@"title"];
    }
    [self applyLocale];
}

- (void)keyboardChanged:(id)sender
{
    NSString *layout = [[_keyboardPopUp selectedItem] representedObject];
    /* Put on the X server at once, so the password is typed with it. */
    if ([_keyboard applyLayout:layout variant:@""]) {
        [_status setStringValue:@""];
    } else {
        [_status setStringValue:NSLocalizedString(@"This layout could not be loaded.", @"")];
    }
    BOOL changed = ![[_keyboard layout] isEqualToString:_initialLayout];
    self.settings.keyboardLayout = changed ? [_keyboard layout] : nil;
    self.settings.keyboardVariant = changed ? [_keyboard variant] : nil;
    [self applyLocale];
}

- (BOOL)canContinue
{
    return [_languagePopUp selectedItem] != nil;
}

@end

#pragma mark - SAPasswordPage

@implementation SAPasswordPage
{
    NSSecureTextField *_passwordField;
    NSSecureTextField *_verifyField;
    NSTextField *_status;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Protect Your Computer", @"");
        self.picture = SAPicture(@"SudoAskPass");
    }
    return self;
}

- (BOOL)isNeeded
{
    return self.settings.accountHasNoPassword;
}

- (NSSecureTextField *)fieldWithLabel:(NSString *)title in:(NSView *)view y:(CGFloat)y
{
    NSTextField *label = SALabel(title, METRICS_FONT_SYSTEM_REGULAR_13);
    [label setAlignment:NSRightTextAlignment];
    [label setFrame:NSMakeRect(0, y + 2, kSALabelWidth, 17)];
    [view addSubview:label];
    CGFloat x = kSALabelWidth + METRICS_SPACE_8;
    NSSecureTextField *field = [[NSSecureTextField alloc]
        initWithFrame:NSMakeRect(x, y, NSWidth([view bounds]) - x, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    /* Checked on every keystroke, so the buttons follow the typing. */
    [field setDelegate:self];
    [view addSubview:field];
    return field;
}

- (NSView *)viewWithFrame:(NSRect)frame
{
    NSView *view = [[NSView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame);
    NSString *intro = [NSString stringWithFormat:
        NSLocalizedString(@"Your account, “%@”, has no password. Anyone who can use this computer can change anything on it.", @""),
        self.settings.accountDisplayName];
    CGFloat y = SAAddText(view, SALabel(intro, METRICS_FONT_SYSTEM_REGULAR_13), 0, NSHeight(frame), width);
    y = SAAddText(view, SALabel(NSLocalizedString(@"Choose a password to protect it. You type it when the computer starts up and when you make changes that affect everyone who uses it.", @""),
                                METRICS_FONT_SYSTEM_REGULAR_13),
                  0, y - METRICS_SPACE_8, width);

    y -= METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _passwordField = [self fieldWithLabel:NSLocalizedString(@"Password:", @"") in:view y:y];
    y -= kSARowGap + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _verifyField = [self fieldWithLabel:NSLocalizedString(@"Verify:", @"") in:view y:y];
    [_passwordField setNextKeyView:_verifyField];
    [_verifyField setNextKeyView:_passwordField];

    CGFloat x = kSALabelWidth + METRICS_SPACE_8;
    y -= METRICS_SPACE_8 + 16;
    _status = SALabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [_status setTextColor:[NSColor systemRedColor]];
    [_status setFrame:NSMakeRect(x, y, width - x, 16)];
    [view addSubview:_status];

    NSTextField *skip = SALabel(NSLocalizedString(@"If you do not want a password now, leave both fields empty and click Skip.", @""),
                                METRICS_FONT_SYSTEM_REGULAR_11);
    [skip setTextColor:[NSColor colorWithCalibratedWhite:0.35 alpha:1.0]];
    SAAddText(view, skip, x, y - METRICS_SPACE_8, width - x);
    return view;
}

- (void)pageDidAppear
{
    [[_passwordField window] makeFirstResponder:_passwordField];
}

- (SAPasswordState)state
{
    return SAPasswordStateFor([_passwordField stringValue], [_verifyField stringValue]);
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    NSString *problem = @"";
    switch ([self state]) {
    case SAPasswordMismatch:
        problem = NSLocalizedString(@"The passwords do not match.", @"");
        break;
    case SAPasswordUnusable:
        problem = NSLocalizedString(@"The password cannot contain a line break.", @"");
        break;
    default:
        break;
    }
    [_status setStringValue:problem];
    [self.controller updateButtons];
}

- (BOOL)canContinue
{
    SAPasswordState state = [self state];
    return state == SAPasswordSkipped || state == SAPasswordReady;
}

- (NSString *)continueTitle
{
    return [self state] == SAPasswordSkipped ? NSLocalizedString(@"Skip", @"")
                                             : NSLocalizedString(@"Continue", @"");
}

- (BOOL)pageShouldContinue
{
    self.settings.password = [self state] == SAPasswordReady ? [_passwordField stringValue] : nil;
    return YES;
}

@end

#pragma mark - SARemoteLoginPage

@implementation SARemoteLoginPage
{
    NSButton *_turnOff;
    NSButton *_leaveOn;
    NSTextField *_risk;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Remote Login", @"");
        self.picture = SAPicture(@"Sharing");
    }
    return self;
}

- (BOOL)isNeeded
{
    return self.settings.remoteLoginRunning;
}

- (NSButton *)radioWithTitle:(NSString *)title in:(NSView *)view y:(CGFloat)y
{
    NSButton *radio = [[NSButton alloc] initWithFrame:NSMakeRect(0, y, NSWidth([view bounds]), METRICS_RADIO_BUTTON_SIZE)];
    [radio setButtonType:NSRadioButton];
    [radio setTitle:title];
    [radio setTarget:self];
    [radio setAction:@selector(choose:)];
    [view addSubview:radio];
    return radio;
}

/* Says what leaving it on means with the password as chosen on the page
 * before, which Back can still change. */
- (NSString *)riskText
{
    if (self.settings.accountHasNoPassword && self.settings.password == nil) {
        return NSLocalizedString(@"Anyone on your network can log in to this computer with SSH and use it as you do, without a password.", @"");
    }
    return NSLocalizedString(@"Anyone on your network who knows your password can log in to this computer with SSH and use it as you do.", @"");
}

- (NSView *)viewWithFrame:(NSRect)frame
{
    NSView *view = [[NSView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame);
    CGFloat y = SAAddText(view, SALabel(NSLocalizedString(@"Remote Login is turned on.", @""), METRICS_FONT_SYSTEM_BOLD_13),
                          0, NSHeight(frame), width);
    _risk = SALabel([self riskText], METRICS_FONT_SYSTEM_REGULAR_13);
    /* Room for the longer of the two texts, so the choices do not move
     * when Back changes which one is shown. */
    NSTextField *longer = SALabel(NSLocalizedString(@"Anyone on your network who knows your password can log in to this computer with SSH and use it as you do.", @""),
                                  METRICS_FONT_SYSTEM_REGULAR_13);
    CGFloat riskHeight = SATextHeight(longer, width);
    y -= METRICS_SPACE_8;
    [_risk setFrame:NSMakeRect(0, y - riskHeight, width, riskHeight)];
    [view addSubview:_risk];
    y -= riskHeight;
    y = SAAddText(view, SALabel(NSLocalizedString(@"Unless you need to reach this computer from another one, turn Remote Login off.", @""),
                                METRICS_FONT_SYSTEM_REGULAR_13),
                  0, y - METRICS_SPACE_8, width);

    y -= METRICS_SPACE_16 + METRICS_RADIO_BUTTON_SIZE;
    _turnOff = [self radioWithTitle:NSLocalizedString(@"Turn off Remote Login (recommended)", @"") in:view y:y];
    y -= METRICS_RADIO_BUTTON_LINE_SPACING + 4;
    _leaveOn = [self radioWithTitle:NSLocalizedString(@"Leave Remote Login on", @"") in:view y:y];
    [_turnOff setState:NSOnState];
    self.settings.turnOffRemoteLogin = YES;

    NSTextField *later = SALabel(NSLocalizedString(@"You can change this later in Sharing preferences.", @""),
                                 METRICS_FONT_SYSTEM_REGULAR_11);
    [later setTextColor:[NSColor colorWithCalibratedWhite:0.35 alpha:1.0]];
    SAAddText(view, later, 0, y - METRICS_SPACE_16, width);
    return view;
}

- (void)pageDidAppear
{
    [_risk setStringValue:[self riskText]];
}

- (void)choose:(id)sender
{
    [_turnOff setState:sender == _turnOff ? NSOnState : NSOffState];
    [_leaveOn setState:sender == _leaveOn ? NSOnState : NSOffState];
    self.settings.turnOffRemoteLogin = (sender == _turnOff);
}

@end

#pragma mark - SAApplyPage

@implementation SAApplyPage
{
    NSProgressIndicator *_progress;
    NSTextField *_status;
    BOOL _running;
    BOOL _failed;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Setting Up Your Computer", @"");
        /* The changes are made with the administrator's password. */
        self.picture = SAPicture(@"SudoAskPass");
    }
    return self;
}

- (NSView *)viewWithFrame:(NSRect)frame
{
    NSView *view = [[NSView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame);
    CGFloat y = SAAddText(view, SALabel(NSLocalizedString(@"Your settings are being saved. You may be asked for your password to allow the changes.", @""),
                                        METRICS_FONT_SYSTEM_REGULAR_13),
                          0, NSHeight(frame), width);
    y -= METRICS_SPACE_16 + 16;
    _progress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, y, width, 16)];
    [_progress setIndeterminate:YES];
    [_progress setHidden:YES];
    [view addSubview:_progress];
    _status = SALabel(@"", METRICS_FONT_SYSTEM_REGULAR_13);
    [[_status cell] setWraps:YES];
    [_status setFrame:NSMakeRect(0, 0, width, y - METRICS_SPACE_16)];
    [view addSubview:_status];
    return view;
}

- (BOOL)canContinue
{
    return !_running;
}

- (BOOL)canGoBack
{
    return !_running;
}

- (NSString *)continueTitle
{
    return _failed ? NSLocalizedString(@"Try Again", @"") : NSLocalizedString(@"Continue", @"");
}

/* Back over this page goes to the page before it, whose choices can be
 * changed; it does not run again until Continue is clicked there. */
- (void)pageDidAppear
{
    [self start];
}

- (BOOL)pageShouldContinue
{
    if (_failed) {
        [self start];
        return NO;
    }
    return YES;
}

/* The account's languages need no administrator; they are saved here. */
- (void)saveLanguages
{
    if (self.settings.languages == nil) {
        return;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *global = [[defaults persistentDomainForName:NSGlobalDomain] mutableCopy];
    if (global == nil) {
        global = [NSMutableDictionary dictionary];
    }
    [global setObject:self.settings.languages forKey:@"NSLanguages"];
    [defaults setPersistentDomain:global forName:NSGlobalDomain];
    [defaults synchronize];
}

- (void)start
{
    _failed = NO;
    self.settings.failure = nil;
    [self saveLanguages];

    NSDictionary *request = [self.settings rootRequest];
    if (request == nil) {
        self.settings.doneSteps = [NSSet set];
        [self.controller performSelector:@selector(goForward) withObject:nil afterDelay:0];
        return;
    }
    _running = YES;
    [_status setStringValue:@""];
    [_progress setHidden:NO];
    [_progress startAnimation:nil];
    [self.controller updateButtons];
    [NSThread detachNewThreadSelector:@selector(runRequest:) toTarget:self withObject:request];
}

/* On a thread of its own, because sudo may ask for the password in a
 * dialog of its own while this waits. */
- (void)runRequest:(NSDictionary *)request
{
    @autoreleasepool {
        NSData *plist = [NSPropertyListSerialization dataWithPropertyList:request
                                                                   format:NSPropertyListXMLFormat_v1_0
                                                                  options:0
                                                                    error:NULL];
        NSString *program = [[NSBundle mainBundle] executablePath];
        NSTask *task = [[NSTask alloc] init];
        if (getuid() == 0) {
            [task setLaunchPath:program];
            [task setArguments:@[SAApplyArgument]];
        } else {
            /* -A asks through SUDO_ASKPASS, -E keeps it and the display. */
            [task setLaunchPath:@"/usr/bin/env"];
            [task setArguments:@[@"sudo", @"-A", @"-E", program, SAApplyArgument]];
        }
        NSPipe *input = [NSPipe pipe];
        NSPipe *output = [NSPipe pipe];
        [task setStandardInput:input];
        /* The root run reports on standard output; what sudo and the
         * password dialog print goes to the log, not onto the page. */
        [task setStandardOutput:output];
        [task setStandardError:[NSFileHandle fileHandleWithStandardError]];
        NSString *text = nil;
        int status = 1;
        @try {
            [task launch];
            [[input fileHandleForWriting] writeData:plist];
            [[input fileHandleForWriting] closeFile];
            NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
            [task waitUntilExit];
            status = [task terminationStatus];
            text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        } @catch (NSException *exception) {
            text = [exception reason];
        }
        NSDictionary *result = @{@"status": @(status), @"output": text ? text : @""};
        [self performSelectorOnMainThread:@selector(requestFinished:) withObject:result waitUntilDone:NO];
    }
}

- (void)requestFinished:(NSDictionary *)result
{
    _running = NO;
    [_progress stopAnimation:nil];
    [_progress setHidden:YES];
    NSString *output = [result objectForKey:@"output"];
    self.settings.doneSteps = SADoneSteps(output);
    if ([[result objectForKey:@"status"] intValue] == 0) {
        [self.controller goForward];
        return;
    }
    _failed = YES;
    NSString *message;
    NSArray *problems = SARootProblems(output);
    if (!SARootRunStarted(output)) {
        /* sudo did not run it: the password was wrong or not given. */
        message = NSLocalizedString(@"Your settings could not be saved, because the administrator password was not given.", @"");
    } else {
        message = NSLocalizedString(@"Some of your settings could not be saved.", @"");
        if ([problems count] > 0) {
            message = [message stringByAppendingFormat:@"\n\n%@", [problems componentsJoinedByString:@"\n"]];
        }
    }
    message = [message stringByAppendingFormat:@"\n\n%@",
        NSLocalizedString(@"Click Try Again, or Go Back to change your choices.", @"")];
    [_status setStringValue:message];
    [_status setTextColor:[NSColor systemRedColor]];
    [self.controller updateButtons];
}

@end

#pragma mark - SAThankYouPage

@implementation SAThankYouPage

- (instancetype)init
{
    self = [super init];
    if (self) {
        self.title = NSLocalizedString(@"Thank You", @"");
    }
    return self;
}

- (BOOL)fillsWindow
{
    return YES;
}

- (BOOL)canGoBack
{
    return NO;
}

- (NSString *)continueTitle
{
    return NSLocalizedString(@"Go", @"");
}

/* One line for each thing that was changed, or left as it was. */
- (NSArray *)summary
{
    SASettings *settings = self.settings;
    NSMutableArray *lines = [NSMutableArray array];
    if ([settings.doneSteps containsObject:@"password"]) {
        [lines addObject:NSLocalizedString(@"Your account has a password now. You type it when the computer starts up.", @"")];
    } else if (settings.accountHasNoPassword) {
        [lines addObject:NSLocalizedString(@"Your account still has no password.", @"")];
    }
    if ([settings.doneSteps containsObject:@"remote-login"]) {
        [lines addObject:NSLocalizedString(@"Remote Login is off.", @"")];
    } else if (settings.remoteLoginRunning) {
        [lines addObject:NSLocalizedString(@"Remote Login is on.", @"")];
    }
    if (settings.languageTitle != nil) {
        [lines addObject:[NSString stringWithFormat:
            NSLocalizedString(@"Log out and log in again to see your applications in %@.", @""),
            settings.languageTitle]];
    }
    return lines;
}

- (NSView *)viewWithFrame:(NSRect)frame
{
    SABackdropView *view = [[SABackdropView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame) - 4 * kSAMargin;
    NSTextField *heading = SALabel(self.title, [NSFont systemFontOfSize:44.0]);
    [heading setAlignment:NSCenterTextAlignment];
    [heading setTextColor:[NSColor colorWithCalibratedRed:0.16 green:0.27 blue:0.45 alpha:1.0]];
    CGFloat y = SAAddText(view, heading, 2 * kSAMargin, NSHeight(frame) - 64.0, width);

    NSTextField *ready = SALabel(NSLocalizedString(@"Your computer is ready to use.", @""), [NSFont systemFontOfSize:15.0]);
    [ready setAlignment:NSCenterTextAlignment];
    y = SAAddText(view, ready, 2 * kSAMargin, y - METRICS_SPACE_16, width);

    NSArray *lines = [self summary];
    if ([lines count] > 0) {
        NSTextField *details = SALabel([lines componentsJoinedByString:@"\n"], METRICS_FONT_SYSTEM_REGULAR_13);
        [details setAlignment:NSCenterTextAlignment];
        [details setTextColor:[NSColor colorWithCalibratedWhite:0.3 alpha:1.0]];
        SAAddText(view, details, 2 * kSAMargin, y - 2 * METRICS_SPACE_16, width);
    }
    return view;
}

@end

#pragma mark - SAWindowController

@implementation SAWindowController
{
    NSWindow *_window;
    NSArray *_pages;
    SASettings *_settings;
    NSInteger _index;
    NSView *_pageArea;
    NSImageView *_pictureView;
    NSTextField *_titleField;
    NSButton *_continueButton;
    NSButton *_backButton;
    BOOL _done;
}

@synthesize window = _window;

- (instancetype)initWithPages:(NSArray *)pages settings:(SASettings *)settings
{
    self = [super init];
    if (self) {
        _pages = [pages copy];
        _settings = settings;
        for (SAPage *page in _pages) {
            page.controller = self;
            page.settings = settings;
        }
        _index = -1;
        [self makeWindow];
    }
    return self;
}

- (void)makeWindow
{
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, kSAWindowWidth, kSAWindowHeight)
                                          styleMask:NSTitledWindowMask | NSClosableWindowMask
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [_window setTitle:NSLocalizedString(@"Setup Assistant", @"")];
    [_window setDelegate:self];
    [_window setReleasedWhenClosed:NO];
    NSView *content = [_window contentView];

    CGFloat right = kSAWindowWidth - METRICS_CONTENT_SIDE_MARGIN;
    _continueButton = [[NSButton alloc] initWithFrame:NSMakeRect(right - kSAButtonWidth, METRICS_CONTENT_BOTTOM_MARGIN,
                                                                 kSAButtonWidth, METRICS_BUTTON_HEIGHT)];
    [_continueButton setBezelStyle:NSRoundedBezelStyle];
    [_continueButton setTarget:self];
    [_continueButton setAction:@selector(continueClicked:)];
    [_continueButton setKeyEquivalent:@"\r"];
    [content addSubview:_continueButton];

    _backButton = [[NSButton alloc] initWithFrame:NSMakeRect(right - 2 * kSAButtonWidth - METRICS_BUTTON_HORIZ_INTERSPACE,
                                                             METRICS_CONTENT_BOTTOM_MARGIN, kSAButtonWidth, METRICS_BUTTON_HEIGHT)];
    [_backButton setBezelStyle:NSRoundedBezelStyle];
    [_backButton setTitle:NSLocalizedString(@"Go Back", @"")];
    [_backButton setTarget:self];
    [_backButton setAction:@selector(backClicked:)];
    [content addSubview:_backButton];

    NSBox *separator = [[NSBox alloc] initWithFrame:NSMakeRect(0, kSAFooterHeight, kSAWindowWidth, 1)];
    [separator setBoxType:NSBoxSeparator];
    [content addSubview:separator];

    _pictureView = [[NSImageView alloc] initWithFrame:NSMakeRect(kSAMargin, kSAWindowHeight - kSAMargin - kSAPictureSide,
                                                                 kSAPictureSide, kSAPictureSide)];
    [_pictureView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_pictureView setEditable:NO];
    [content addSubview:_pictureView];

    _titleField = SALabel(@"", [NSFont boldSystemFontOfSize:22.0]);
    [[_titleField cell] setWraps:NO];
    [_titleField setFrame:NSMakeRect(kSABodyLeft, kSAWindowHeight - kSAMargin - kSATitleHeight,
                                     kSAWindowWidth - kSABodyLeft - kSAMargin, kSATitleHeight)];
    [content addSubview:_titleField];
}

- (void)show
{
    [self showPageAtIndex:[self neededPageFrom:0 step:1]];
    [_window center];
    [_window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (NSInteger)neededPageFrom:(NSInteger)index step:(NSInteger)step
{
    while (index >= 0 && index < (NSInteger)[_pages count] && ![[_pages objectAtIndex:index] isNeeded]) {
        index += step;
    }
    return index;
}

- (SAPage *)currentPage
{
    return (_index >= 0 && _index < (NSInteger)[_pages count]) ? [_pages objectAtIndex:_index] : nil;
}

- (void)showPageAtIndex:(NSInteger)index
{
    if (index < 0 || index >= (NSInteger)[_pages count]) {
        return;
    }
    _index = index;
    SAPage *page = [self currentPage];
    [_pageArea removeFromSuperview];

    NSRect frame;
    if ([page fillsWindow]) {
        frame = NSMakeRect(0, kSAFooterHeight + 1, kSAWindowWidth, kSAWindowHeight - kSAFooterHeight - 1);
    } else {
        CGFloat top = kSAWindowHeight - kSAMargin - kSATitleHeight - METRICS_SPACE_16;
        frame = NSMakeRect(kSABodyLeft, kSAFooterHeight + kSAMargin,
                           kSAWindowWidth - kSABodyLeft - kSAMargin, top - kSAFooterHeight - kSAMargin);
    }
    _pageArea = [page viewWithFrame:frame];
    [[_window contentView] addSubview:_pageArea positioned:NSWindowBelow relativeTo:nil];

    [_pictureView setHidden:[page fillsWindow]];
    [_titleField setHidden:[page fillsWindow]];
    [_pictureView setImage:page.picture];
    [_titleField setStringValue:page.title ? page.title : @""];
    [_window makeFirstResponder:nil];
    [self updateButtons];
    [page pageDidAppear];
}

- (void)updateButtons
{
    SAPage *page = [self currentPage];
    [_continueButton setTitle:[page continueTitle]];
    [_continueButton setEnabled:[page canContinue]];
    BOOL back = [page canGoBack] && [self neededPageFrom:_index - 1 step:-1] >= 0;
    [_backButton setHidden:![page canGoBack]];
    [_backButton setEnabled:back];
}

- (void)goForward
{
    NSInteger next = [self neededPageFrom:_index + 1 step:1];
    if (next >= (NSInteger)[_pages count]) {
        [self finish];
        return;
    }
    [self showPageAtIndex:next];
}

- (void)continueClicked:(id)sender
{
    SAPage *page = [self currentPage];
    if (![page canContinue] || ![page pageShouldContinue]) {
        return;
    }
    [self goForward];
}

- (void)backClicked:(id)sender
{
    NSInteger previous = [self neededPageFrom:_index - 1 step:-1];
    /* The page that saves the settings runs when it is reached, so going
     * back passes over it. */
    while (previous >= 0 && [[_pages objectAtIndex:previous] isKindOfClass:[SAApplyPage class]]) {
        previous = [self neededPageFrom:previous - 1 step:-1];
    }
    if (previous >= 0) {
        [self showPageAtIndex:previous];
    }
}

- (void)finish
{
    if (_done) {
        return;
    }
    _done = YES;
    [_window orderOut:nil];
    if (self.finished) {
        self.finished();
    }
}

/* Leaving before the end asks first, since the account keeps no password
 * and Remote Login stays as it is. */
- (BOOL)confirmQuit
{
    if (_done || [[self currentPage] isKindOfClass:[SAThankYouPage class]]) {
        return YES;
    }
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Are you sure you want to quit Setup Assistant?", @"")];
    [alert setInformativeText:NSLocalizedString(@"Setup Assistant does not open again by itself. You can open it later from the Utilities folder, and turn off Remote Login in Sharing preferences.", @"")];
    [alert addButtonWithTitle:NSLocalizedString(@"Quit", @"")];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
    [alert setAlertStyle:NSWarningAlertStyle];
    return [alert runModal] == NSAlertFirstButtonReturn;
}

- (BOOL)windowShouldClose:(id)sender
{
    if ([self confirmQuit]) {
        _done = YES;
        if (self.finished) {
            self.finished();
        }
    }
    return NO;
}

@end
