/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SetupAssistantSteps.h"
#import "SAWelcomeRules.h"
#import <KeyboardManager.h>
#import "KeyboardBackend.h"
#import "SAWorldMap.h"
#import <AppearanceMetrics.h>

/* The greeting and the closing page leave this much room at the sides. */
static const CGFloat kSAMargin = 24.0;
/* Labels before the fields end 8 points before them. */
static const CGFloat kSALabelWidth = 90.0;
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

NSString *const SAKeyboardDomain = @"KeyboardPreferences";

#pragma mark - SASettings

@implementation SASettings

- (NSDictionary *)rootRequest
{
    NSMutableDictionary *request = [NSMutableDictionary dictionary];
    if (self.keyboardLayout != nil) {
        [request setObject:self.keyboardLayout forKey:SARequestKeyboardLayout];
        [request setObject:self.keyboardVariant ? self.keyboardVariant : @"" forKey:SARequestKeyboardVariant];
    }
    if (self.timeZone != nil) {
        [request setObject:self.timeZone forKey:SARequestTimeZone];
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

#pragma mark - SAStep

@implementation SAStep

+ (NSString *)pageTitle
{
    return @"";
}

- (instancetype)initWithSettings:(SASettings *)settings
{
    return [self initWithTitle:[[self class] pageTitle] settings:settings];
}

- (instancetype)initWithTitle:(NSString *)title settings:(SASettings *)settings
{
    self = [super initWithTitle:title description:@"" view:nil];
    if (self) {
        _settings = settings;
        self.canProceed = YES;
    }
    return self;
}

- (NSView *)makeViewWithFrame:(NSRect)frame
{
    return [[NSView alloc] initWithFrame:frame];
}

- (NSView *)stepView
{
    if (self.view == nil) {
        NSSize size = [self stepFillsWindow] ? [GSAssistantWindow installerFullWindowContentSize]
                                              : [GSAssistantWindow installerStepContentSize];
        self.view = [self makeViewWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    }
    return self.view;
}

- (BOOL)stepFillsWindow
{
    return NO;
}

- (BOOL)canGoBack
{
    return YES;
}

- (NSString *)continueButtonTitle
{
    return NSLocalizedString(@"Continue", @"");
}

@end

#pragma mark - SAWelcomeStep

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

@implementation SAWelcomeStep

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"Welcome", @"");
}

- (BOOL)stepFillsWindow
{
    return YES;
}

- (BOOL)canGoBack
{
    return NO;
}

- (NSView *)makeViewWithFrame:(NSRect)frame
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

#pragma mark - SALanguageStep

/* The language code of a locale such as de_DE.UTF-8. */
static NSString *SALanguageCode(NSString *locale)
{
    return [[locale componentsSeparatedByString:@"_"] objectAtIndex:0];
}

@implementation SALanguageStep
{
    NSPopUpButton *_languagePopUp;
    NSPopUpButton *_keyboardPopUp;
    NSButton *_commandCheckbox;
    NSTextField *_status;
    KeyboardManager *_keyboard;
    NSString *_initialLanguage;
    NSString *_initialLayout;
    BOOL _initialCommandKeyboard;
}

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"Language and Keyboard", @"");
}

- (instancetype)initWithTitle:(NSString *)title settings:(SASettings *)settings
{
    self = [super initWithTitle:title settings:settings];
    if (self) {
        _keyboard = [[KeyboardManager alloc] init];
        /* The layout the computer uses now, so Continue without a change
         * leaves it alone. */
        [_keyboard detectKeyboardWithPasswd:NULL];
        _initialLayout = [[_keyboard layout] copy];
        /* As the Keyboard pane decides it: the user's own choice once
         * made, otherwise whether such a keyboard is attached, which is
         * also what the login screen went by. */
        NSDictionary *saved = [[NSUserDefaults standardUserDefaults] persistentDomainForName:SAKeyboardDomain];
        id choice = [saved objectForKey:KeyboardBackendCommandKeyboardKey];
        _initialCommandKeyboard = [choice respondsToSelector:@selector(boolValue)]
            ? [choice boolValue]
            : [KeyboardBackend commandKeyboardAttached];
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

- (NSView *)makeViewWithFrame:(NSRect)frame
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

    y -= METRICS_SPACE_8 + METRICS_RADIO_BUTTON_SIZE;
    CGFloat x = kSALabelWidth + METRICS_SPACE_8;
    _commandCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(x, y, width - x, METRICS_RADIO_BUTTON_SIZE)];
    [_commandCheckbox setButtonType:NSSwitchButton];
    /* The same words as the Keyboard pane's checkbox, which names the
     * keyboard by its maker, as its owners know it. */
    [_commandCheckbox setTitle:NSLocalizedString(@"Apple keyboard", @"")];
    [_commandCheckbox setState:_initialCommandKeyboard ? NSOnState : NSOffState];
    [_commandCheckbox setTarget:self];
    [_commandCheckbox setAction:@selector(keyboardChanged:)];
    [view addSubview:_commandCheckbox];
    y -= kSARowGap + METRICS_TEXT_INPUT_FIELD_HEIGHT;

    NSTextField *tryLabel = SALabel(NSLocalizedString(@"Try It:", @""), METRICS_FONT_SYSTEM_REGULAR_13);
    [tryLabel setAlignment:NSRightTextAlignment];
    [tryLabel setFrame:NSMakeRect(0, y + 2, kSALabelWidth, 17)];
    [view addSubview:tryLabel];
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
    BOOL command = [_commandCheckbox state] == NSOnState;
    [_keyboard chooseLayout:layout variant:@""];
    /* Put on the X server at once, so the password is typed with it. */
    NSString *setxkbmap = [KeyboardBackend findSetxkbmap];
    NSString *error = nil;
    if (setxkbmap != nil
        && [KeyboardBackend applyLayout:layout
                                variant:@""
                                options:command ? KeyboardBackendCommandKeyboardOption : @""
                              setxkbmap:setxkbmap
                                  error:&error]) {
        [_status setStringValue:@""];
    } else {
        NSLog(@"SetupAssistant: keyboard layout %@: %@", layout, error);
        [_status setStringValue:NSLocalizedString(@"This layout could not be loaded.", @"")];
    }
    BOOL changed = ![[_keyboard layout] isEqualToString:_initialLayout];
    self.settings.keyboardLayout = changed ? [_keyboard layout] : nil;
    self.settings.keyboardVariant = changed ? [_keyboard variant] : nil;
    self.settings.commandKeyboard = (changed || command != _initialCommandKeyboard) ? @(command) : nil;
    self.settings.currentKeyboardLayout = layout;
    [self applyLocale];
}

- (BOOL)canContinue
{
    return [_languagePopUp selectedItem] != nil;
}

@end

#pragma mark - SATimeZoneStep

/* The zone the computer is set to: the file etc/localtime links to, which
 * is what every program goes by, else what the library says. */
static NSString *SACurrentZoneName(void)
{
    NSString *link = [[NSFileManager defaultManager] pathContentOfSymbolicLinkAtPath:@"/etc/localtime"];
    NSRange marker = [link rangeOfString:@"zoneinfo/"];
    if (marker.location != NSNotFound) {
        return [link substringFromIndex:NSMaxRange(marker)];
    }
    return [[NSTimeZone systemTimeZone] name];
}

@implementation SATimeZoneStep
{
    NSArray *_zones;
    NSString *_currentZone;
    NSDictionary *_titles;      /* combo box title -> zone entry */
    NSDictionary *_countries;   /* code -> English name */
    SAWorldMapView *_map;
    NSComboBox *_cityBox;
    NSTextField *_details;
    BOOL _pickedByUser;
}

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"Time Zone", @"");
}

- (instancetype)initWithTitle:(NSString *)title settings:(SASettings *)settings
{
    self = [super initWithTitle:title settings:settings];
    if (self) {
        NSString *table = [NSString stringWithContentsOfFile:SAZoneTablePath encoding:NSUTF8StringEncoding error:NULL];
        _zones = SAZoneTableEntries(table);
        _currentZone = [SACurrentZoneName() copy];
        _countries = SACountryNames([NSString stringWithContentsOfFile:SACountryTablePath
                                                              encoding:NSUTF8StringEncoding error:NULL]);
    }
    return self;
}

/* Only where the system has the list of zones to pick from. */
- (BOOL)hasZones
{
    return [_zones count] > 0;
}

- (NSString *)titleForZone:(NSDictionary *)entry
{
    NSString *code = [entry objectForKey:@"country"];
    NSString *country = [[NSLocale currentLocale] displayNameForKey:NSLocaleCountryCode value:code];
    if ([country length] == 0) {
        country = [_countries objectForKey:code];
    }
    NSString *city = SAZoneCityName([entry objectForKey:@"zone"]);
    return [country length] > 0 ? [NSString stringWithFormat:@"%@ - %@", city, country] : city;
}

- (NSDictionary *)entryForZone:(NSString *)name
{
    for (NSDictionary *entry in _zones) {
        if ([[entry objectForKey:@"zone"] isEqualToString:name]) {
            return entry;
        }
    }
    return nil;
}

- (NSView *)makeViewWithFrame:(NSRect)frame
{
    NSView *view = [[NSView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame);
    CGFloat y = SAAddText(view, SALabel(NSLocalizedString(@"Click your part of the world on the map, then choose the city closest to you.", @""),
                                        METRICS_FONT_SYSTEM_REGULAR_13),
                          0, NSHeight(frame), width);

    CGFloat mapHeight = [SAWorldMapView heightForWidth:width];
    y -= METRICS_SPACE_8 + mapHeight;
    _map = [[SAWorldMapView alloc] initWithFrame:NSMakeRect(0, y, width, mapHeight)];
    _map.zones = _zones;
    __weak SATimeZoneStep *weakSelf = self;
    _map.picked = ^(NSDictionary *zone) {
        [weakSelf choose:zone byUser:YES];
    };
    [view addSubview:_map];

    y -= METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    NSTextField *label = SALabel(NSLocalizedString(@"Closest City:", @""), METRICS_FONT_SYSTEM_REGULAR_13);
    [label setAlignment:NSRightTextAlignment];
    [label setFrame:NSMakeRect(0, y + 2, kSALabelWidth, 17)];
    [view addSubview:label];
    CGFloat x = kSALabelWidth + METRICS_SPACE_8;
    _cityBox = [[NSComboBox alloc] initWithFrame:NSMakeRect(x, y, width - x, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    NSMutableDictionary *titles = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in _zones) {
        [titles setObject:entry forKey:[self titleForZone:entry]];
    }
    _titles = titles;
    [_cityBox addItemsWithObjectValues:[[titles allKeys] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]];
    [_cityBox setCompletes:YES];
    [_cityBox setNumberOfVisibleItems:12];
    [_cityBox setTarget:self];
    [_cityBox setAction:@selector(cityTyped:)];
    [_cityBox setDelegate:self];
    [view addSubview:_cityBox];

    y -= METRICS_SPACE_8 + 16;
    _details = SALabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [_details setTextColor:[NSColor colorWithCalibratedWhite:0.35 alpha:1.0]];
    [_details setFrame:NSMakeRect(x, y, width - x, 16)];
    [view addSubview:_details];
    return view;
}

/* Where the user has not picked yet: the zone the computer is set to, or
 * when that is no place (UTC on a new system) the one the keyboard
 * suggests. */
- (void)stepWillAppear
{
    if (_pickedByUser) {
        return;
    }
    NSDictionary *entry = [self entryForZone:_currentZone];
    if (entry == nil) {
        KeyboardManager *keyboard = [[KeyboardManager alloc] init];
        NSString *layout = self.settings.currentKeyboardLayout;
        if (layout == nil) {
            [keyboard detectKeyboardWithPasswd:NULL];
            layout = [keyboard layout];
        }
        NSString *suggested = layout ? [keyboard suggestedTimezoneFromLayout:layout] : nil;
        entry = suggested ? [self entryForZone:suggested] : nil;
    }
    [self stepView];
    [self choose:entry byUser:NO];
}

- (void)choose:(NSDictionary *)entry byUser:(BOOL)byUser
{
    if (entry == nil) {
        return;
    }
    _pickedByUser = _pickedByUser || byUser;
    _map.selectedZone = entry;
    [_map setNeedsDisplay:YES];
    [_cityBox setStringValue:[self titleForZone:entry]];

    NSString *name = [entry objectForKey:@"zone"];
    NSTimeZone *zone = [NSTimeZone timeZoneWithName:name];
    NSInteger minutes = [zone secondsFromGMT] / 60;
    NSDateFormatter *clock = [[NSDateFormatter alloc] init];
    [clock setDateFormat:@"HH:mm"];
    [clock setTimeZone:zone];
    [_details setStringValue:[NSString stringWithFormat:@"%@ (UTC%c%02ld:%02ld)  %@",
        [zone abbreviation] ? [zone abbreviation] : name,
        minutes < 0 ? '-' : '+', (long)(labs((long)minutes) / 60), (long)(labs((long)minutes) % 60),
        [clock stringFromDate:[NSDate date]]]];

    BOOL changed = ![name isEqualToString:_currentZone];
    self.settings.timeZone = changed ? name : nil;
    self.settings.timeZoneCity = SAZoneCityName(name);
}

- (void)cityTyped:(id)sender
{
    NSDictionary *entry = [_titles objectForKey:[_cityBox stringValue]];
    if (entry != nil) {
        [self choose:entry byUser:YES];
    }
}

- (void)comboBoxSelectionDidChange:(NSNotification *)notification
{
    id value = [_cityBox objectValueOfSelectedItem];
    NSDictionary *entry = value ? [_titles objectForKey:value] : nil;
    if (entry != nil) {
        [self choose:entry byUser:YES];
    }
}

- (void)controlTextDidEndEditing:(NSNotification *)notification
{
    [self cityTyped:nil];
}

@end

#pragma mark - SAPasswordStep

@implementation SAPasswordStep
{
    NSSecureTextField *_passwordField;
    NSSecureTextField *_verifyField;
    NSTextField *_status;
}

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"User", @"");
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

- (NSView *)makeViewWithFrame:(NSRect)frame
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

- (void)stepDidAppear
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
    /* The window asks no page before leaving it, so the choice is kept
     * as it is typed. */
    self.settings.password = [self state] == SAPasswordReady ? [_passwordField stringValue] : nil;
    [self.assistantWindow updateNavigationButtons];
}

- (BOOL)canContinue
{
    SAPasswordState state = [self state];
    return state == SAPasswordSkipped || state == SAPasswordReady;
}

- (NSString *)continueButtonTitle
{
    return [self state] == SAPasswordSkipped ? NSLocalizedString(@"Skip", @"")
                                             : NSLocalizedString(@"Continue", @"");
}


@end

#pragma mark - SARemoteLoginStep

@implementation SARemoteLoginStep
{
    NSButton *_turnOff;
    NSButton *_leaveOn;
    NSTextField *_risk;
}

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"Remote Login", @"");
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

- (NSView *)makeViewWithFrame:(NSRect)frame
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

- (void)stepWillAppear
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

#pragma mark - SAApplyStep

@implementation SAApplyStep
{
    NSProgressIndicator *_progress;
}

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"Saving Settings", @"");
}

- (NSView *)makeViewWithFrame:(NSRect)frame
{
    NSView *view = [[NSView alloc] initWithFrame:frame];
    CGFloat width = NSWidth(frame);
    CGFloat y = SAAddText(view, SALabel(NSLocalizedString(@"Your settings are being saved. You may be asked for your password to allow the changes.", @""),
                                        METRICS_FONT_SYSTEM_REGULAR_13),
                          0, NSHeight(frame), width);
    y -= METRICS_SPACE_16 + 16;
    _progress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, y, width, 16)];
    [_progress setIndeterminate:YES];
    [view addSubview:_progress];
    return view;
}

/* The page goes on by itself once the settings are saved; a failure shows
 * the assistant's error page, whose Go Back returns to the page before
 * this one, and Continue there tries again. */
- (BOOL)canContinue
{
    return NO;
}

- (BOOL)canGoBack
{
    return NO;
}

- (void)stepDidAppear
{
    [self start];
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

/* The keyboard as the Keyboard pane keeps it for the account, which the
 * session puts on at every login; the pane's other values stay. */
- (void)saveKeyboard
{
    NSNumber *command = self.settings.commandKeyboard;
    if (command == nil) {
        return;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *domain = [[defaults persistentDomainForName:SAKeyboardDomain] mutableCopy];
    if (domain == nil) {
        domain = [NSMutableDictionary dictionary];
    }
    [domain setObject:self.settings.currentKeyboardLayout forKey:@"layout"];
    [domain setObject:@"" forKey:@"variant"];
    [domain setObject:[command boolValue] ? KeyboardBackendCommandKeyboardOption : @"" forKey:@"options"];
    [domain setObject:command forKey:KeyboardBackendCommandKeyboardKey];
    [defaults setPersistentDomain:domain forName:SAKeyboardDomain];
    [defaults synchronize];
}

- (void)start
{
    [self saveLanguages];
    [self saveKeyboard];

    NSDictionary *request = [self.settings rootRequest];
    if (request == nil) {
        self.settings.doneSteps = [NSSet set];
        /* Not from inside the window's own showing of this page. */
        [self.assistantWindow performSelector:@selector(goToNextStep) withObject:nil afterDelay:0];
        return;
    }
    [_progress startAnimation:nil];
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
    [_progress stopAnimation:nil];
    NSString *output = [result objectForKey:@"output"];
    self.settings.doneSteps = SADoneSteps(output);
    if ([[result objectForKey:@"status"] intValue] == 0) {
        [self.assistantWindow goToNextStep];
        return;
    }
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
        NSLocalizedString(@"Click Go Back to try again or to change your choices.", @"")];
    NSInteger index = [[self.assistantWindow steps] indexOfObject:self];
    [self.assistantWindow showErrorPageWithTitle:NSLocalizedString(@"Your Settings Were Not Saved", @"")
                                         message:message
                             returnToStepAtIndex:index > 0 ? index - 1 : NSNotFound];
}

@end

#pragma mark - SAThankYouStep

@implementation SAThankYouStep

+ (NSString *)pageTitle
{
    return NSLocalizedString(@"Thank You", @"");
}

- (BOOL)stepFillsWindow
{
    return YES;
}

- (BOOL)canGoBack
{
    return NO;
}

- (NSString *)continueButtonTitle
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
    if ([settings.doneSteps containsObject:@"time-zone"]) {
        [lines addObject:[NSString stringWithFormat:
            NSLocalizedString(@"The clock shows the time in %@.", @""), settings.timeZoneCity]];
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

- (NSView *)makeViewWithFrame:(NSRect)frame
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
