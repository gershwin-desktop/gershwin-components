/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "KeyboardManager.h"
#import "KeyboardConfiguration.h"
#import "KeyboardBackend.h"
#include <stdlib.h>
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
- (void)dealloc
{
    [_layout release];
    [_variant release];
    [_options release];
    [_model release];
    [_lastError release];
    [_language release];
    [_detectionLog release];
    [super dealloc];
}
- (BOOL)detectKeyboardWithPasswd:(const struct passwd *)pwd
{
    [_lastError release]; _lastError = nil;

    NSMutableString *log = [NSMutableString string];
    KeyboardDetection detected;
    KeyboardConfigurationSetLogFunction(KeyboardConfigurationLogToString, log);
    KeyboardConfigurationDetect(pwd, _model, &detected);
    KeyboardConfigurationSetLogFunction(NULL, NULL);

    [_layout release];       _layout = [@(detected.layout) copy];
    [_variant release];      _variant = [@(detected.variant) copy];
    [_options release];      _options = [[self optionsWithCommandKeyFrom:@(detected.options) log:log] copy];
    [_language release];     _language = detected.language ? [@(detected.language) copy] : nil;
    [_detectionLog release]; _detectionLog = [log copy];

    NSLog(@"KeyboardManager: Keyboard: %@ variant=%@ options=%@ model=%@",
          _layout, _variant, _options, _model);
    return YES;
}
/* GNUstep takes the key that sends Alt_L as Cmd.  On a keyboard with
 * Command keys the key next to the space bar sends Super, so the login
 * screen swaps the two there, as the session does later for users who
 * have not set the Keyboard pane's checkbox either way. */
- (NSString *)optionsWithCommandKeyFrom:(NSString *)options log:(NSMutableString *)log
{
    NSMutableArray *keyboards = [NSMutableArray array];
    BOOL commandKeyboard = [KeyboardBackend commandKeyboardAttachedLog:keyboards];
    [log appendString:@"\nCmd key\n"];
    if ([keyboards count] == 0) {
        [log appendString:@"    no keyboard listed\n"];
    }
    for (NSString *line in keyboards) {
        [log appendFormat:@"    %@\n", line];
    }
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *option in [options componentsSeparatedByString:@","]) {
        if ([option length] > 0) {
            [list addObject:option];
        }
    }
    if (!commandKeyboard) {
        [log appendString:@"    → Alt is Cmd\n"];
    } else {
        if (![list containsObject:KeyboardBackendCommandKeyboardOption]) {
            [list addObject:KeyboardBackendCommandKeyboardOption];
        }
        [log appendFormat:@"    → keyboard with Command keys: Command (Meta) is Cmd (%@)\n",
                          KeyboardBackendCommandKeyboardOption];
    }
    NSString *result = [list componentsJoinedByString:@","];
    [log appendFormat:@"    Options: %@\n", [result length] > 0 ? result : @"(none)"];
    return result;
}
- (BOOL)persistConfiguration
{
    if (!_layout) {
        [_lastError release];
        _lastError = [@"No layout detected, cannot persist" copy];
        return NO;
    }
    KeyboardConfigurationWrite([_layout UTF8String],
                               [_variant UTF8String],
                               [_options UTF8String],
                               NO);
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
        [_lastError release];
        _lastError = [@"No layout detected, cannot apply" copy];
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
    [_language release];
    _language = [localeString copy];

    [self applyLanguage];
    return YES;
}
- (BOOL)applyLayout:(NSString *)layout variant:(NSString *)variant
{
    if (!layout || [layout length] == 0) {
        return NO;
    }
    return KeyboardConfigurationApplyToXServer([layout UTF8String],
                                               [variant UTF8String],
                                               [_options UTF8String]);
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
- (void)clearTransientData
{
    [_detectionLog release];
    _detectionLog = nil;
    [_lastError release];
    _lastError = nil;
    [_options release];
    _options = nil;
    [_model release];
    _model = nil;
}
@end
