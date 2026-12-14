/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "KeyboardManager.h"
#import "KeyboardConfiguration.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

NSString *const KeyboardManagerSaveLayoutArgument = @"--save-keyboard-layout";

int KeyboardManagerSaveLayoutMain(int argc, const char **argv)
{
    if (argc != 4 || strcmp(argv[1], [KeyboardManagerSaveLayoutArgument UTF8String]) != 0) {
        return -1;
    }
    @autoreleasepool {
        KeyboardManager *manager = [[KeyboardManager alloc] init];
        [manager chooseLayout:@(argv[2]) variant:@(argv[3])];
        if (![manager persistConfiguration]) {
            fprintf(stderr, "%s\n", [[manager lastError] UTF8String]);
            return 1;
        }
    }
    return 0;
}

@implementation KeyboardManager
@synthesize layout = _layout;
@synthesize variant = _variant;
@synthesize options = _options;
@synthesize model = _model;
@synthesize lastError = _lastError;
@synthesize detectionLog = _detectionLog;
@synthesize language = _language;
- (id)init
{
    self = [super init];
    if (self) {
        _layout = nil;
        _variant = nil;
        _options = nil;
        _model = [@"pc105" copy];
        _lastError = nil;
    }
    return self;
}
- (BOOL)detectKeyboardWithPasswd:(const struct passwd *)pwd
{
    _lastError = nil;

    NSMutableString *log = [NSMutableString string];
    KeyboardDetection detected;
    KeyboardConfigurationSetLogFunction(KeyboardConfigurationLogToString, (__bridge void *)log);
    KeyboardConfigurationDetect(pwd, _model, &detected);
    KeyboardConfigurationSetLogFunction(NULL, NULL);

    _layout = @(detected.layout);
    _variant = @(detected.variant);
    _options = @(detected.options);
    _language = detected.language ? @(detected.language) : nil;
    _detectionLog = [log copy];

    NSLog(@"KeyboardManager: Keyboard: %@ variant=%@ options=%@ model=%@",
          _layout, _variant, _options, _model);
    return YES;
}
- (BOOL)persistConfiguration
{
    if (!_layout) {
        _lastError = @"No layout detected, cannot persist";
        return NO;
    }
    NSString *error = KeyboardConfigurationWrite([_layout UTF8String],
                                                 [_variant UTF8String],
                                                 [_options UTF8String],
                                                 _layoutChosen);
    if (error != nil) {
        _lastError = error;
        return NO;
    }
    return YES;
}
- (BOOL)persistLanguage
{
    if (!_language) {
        NSLog(@"KeyboardManager: No language to persist (not available from any source)");
        return NO;
    }
    KeyboardConfigurationWriteLocale([_language UTF8String]);
    NSLog(@"KeyboardManager: Language file(s) written for %@", _language);
    return YES;
}
- (BOOL)applyLanguage
{
    if (!_language) {
        NSLog(@"KeyboardManager: No language to apply");
        return NO;
    }
    setenv("LANG", [_language UTF8String], 1);
    NSString *langNoEncoding = [[_language componentsSeparatedByString:@"."] firstObject];
    if (langNoEncoding) {
        setenv("LANGUAGE", [langNoEncoding UTF8String], 1);
        setenv("LC_ALL", [_language UTF8String], 1);
    }
    NSLog(@"KeyboardManager: Exported LANG=%@ LANGUAGE=%@", _language, langNoEncoding ? langNoEncoding : @"(none)");
    return YES;
}
- (BOOL)applyToXServer
{
    if (!_layout) {
        _lastError = @"No layout detected, cannot apply";
        return NO;
    }
    return KeyboardConfigurationApplyToXServer([_layout UTF8String],
                                               [_variant UTF8String],
                                               [_options UTF8String]);
}
- (BOOL)applyUserLanguage:(NSString *)localeString
{
    if (!localeString || [localeString length] == 0) {
        return NO;
    }
    _language = localeString;

    [self applyLanguage];
    return YES;
}
- (void)chooseLayout:(NSString *)layout variant:(NSString *)variant
{
    _layout = [layout copy];
    _variant = [variant length] > 0 ? [variant copy] : @"";
    if (_options == nil) {
        _options = @"";
    }
    _layoutChosen = YES;
}
- (BOOL)applyLayout:(NSString *)layout variant:(NSString *)variant
{
    if (!layout || [layout length] == 0) {
        return NO;
    }
    if (!KeyboardConfigurationApplyToXServer([layout UTF8String],
                                             [variant UTF8String],
                                             [_options UTF8String])) {
        return NO;
    }
    [self chooseLayout:layout variant:variant];
    return YES;
}
+ (NSDictionary *)localesByLayout
{
    return KeyboardConfigurationLocalesByLayout();
}
+ (NSArray *)commandSavingLayout:(NSString *)layout
                         variant:(NSString *)variant
                          asRoot:(BOOL)asRoot
{
    NSArray *tool = @[[[NSBundle mainBundle] executablePath], KeyboardManagerSaveLayoutArgument,
                      layout, variant ? variant : @""];
    return asRoot ? tool : [@[@"sudo", @"-A", @"-E"] arrayByAddingObjectsFromArray:tool];
}
- (BOOL)setupWithPasswd:(const struct passwd *)pwd
{
    if (![self detectKeyboardWithPasswd:pwd]) return NO;
    // Only apply env vars and X11 layout - do NOT persist config files.
    // Persisting would override the user's dropdown choice when the
    // session starts. The dropdown always has the last word.
    [self applyLanguage];
    [self applyToXServer];
    return YES;
}

- (NSDictionary *)suggestedRegionFromLayout:(NSString *)layout
{
    static NSDictionary *layoutToRegion = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        layoutToRegion = @{
            @"de": @{@"region": @"Germany", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"fr": @{@"region": @"France", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"es": @{@"region": @"Spain", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"it": @{@"region": @"Italy", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"pt": @{@"region": @"Portugal", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"nl": @{@"region": @"Netherlands", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"be": @{@"region": @"Belgium", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"at": @{@"region": @"Austria", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"ch": @{@"region": @"Switzerland", @"currency": @"CHF (Fr.)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"pl": @{@"region": @"Poland", @"currency": @"PLN (zł)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"cz": @{@"region": @"Czech Republic", @"currency": @"CZK (Kč)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"sk": @{@"region": @"Slovakia", @"currency": @"EUR (€)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"hu": @{@"region": @"Hungary", @"currency": @"HUF (Ft)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"ru": @{@"region": @"Russia", @"currency": @"RUB (₽)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"ua": @{@"region": @"Ukraine", @"currency": @"UAH (₴)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"jp": @{@"region": @"Japan", @"currency": @"JPY (¥)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"kr": @{@"region": @"South Korea", @"currency": @"KRW (₩)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"cn": @{@"region": @"China", @"currency": @"CNY (¥)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"in": @{@"region": @"India", @"currency": @"INR (₹)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"gb": @{@"region": @"United Kingdom", @"currency": @"GBP (£)", @"measurement": @"Imperial (miles, pounds)"},
            @"ie": @{@"region": @"Ireland", @"currency": @"EUR (€)", @"measurement": @"Imperial (miles, pounds)"},
            @"au": @{@"region": @"Australia", @"currency": @"AUD ($)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"nz": @{@"region": @"New Zealand", @"currency": @"NZD ($)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"ca": @{@"region": @"Canada", @"currency": @"CAD ($)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"us": @{@"region": @"United States", @"currency": @"USD ($)", @"measurement": @"Imperial (miles, pounds)"},
            @"br": @{@"region": @"Brazil", @"currency": @"BRL (R$)", @"measurement": @"Metric (kilometers, kilograms)"},
            @"mx": @{@"region": @"Mexico", @"currency": @"MXN ($)", @"measurement": @"Metric (kilometers, kilograms)"},
        };
    });

    NSString *key = layout;
    if (!key || [key length] == 0) return nil;
    return layoutToRegion[key];
}

- (NSString *)suggestedTimezoneFromLayout:(NSString *)layout
{
    static NSDictionary *layoutToTimezone = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        layoutToTimezone = @{
            @"de": @"Europe/Berlin",
            @"fr": @"Europe/Paris",
            @"es": @"Europe/Madrid",
            @"it": @"Europe/Rome",
            @"pt": @"Europe/Lisbon",
            @"nl": @"Europe/Amsterdam",
            @"be": @"Europe/Brussels",
            @"at": @"Europe/Vienna",
            @"ch": @"Europe/Zurich",
            @"pl": @"Europe/Warsaw",
            @"cz": @"Europe/Prague",
            @"sk": @"Europe/Bratislava",
            @"hu": @"Europe/Budapest",
            @"ru": @"Europe/Moscow",
            @"ua": @"Europe/Kiev",
            @"jp": @"Asia/Tokyo",
            @"kr": @"Asia/Seoul",
            @"cn": @"Asia/Shanghai",
            @"in": @"Asia/Kolkata",
            @"gb": @"Europe/London",
            @"ie": @"Europe/Dublin",
            @"au": @"Australia/Sydney",
            @"nz": @"Pacific/Auckland",
            @"ca": @"America/Toronto",
            @"us": @"America/New_York",
            @"br": @"America/Sao_Paulo",
            @"mx": @"America/Mexico_City",
        };
    });

    NSString *key = layout;
    if (!key || [key length] == 0) return nil;
    return layoutToTimezone[key];
}
@end
