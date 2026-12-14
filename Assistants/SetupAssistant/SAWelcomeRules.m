/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SAWelcomeRules.h"

NSString *const SALocalUsersPath = @"/Local/Library/DirectoryServices/Users.plist";
NSString *const SADirectoryTool = @"/System/Library/Tools/dscli";
NSString *const SASharingHelper = @"/System/Library/Tools/sharing-helper";

NSString *const SAStartedAtLoginArgument = @"-SAStartedAtLogin";
NSString *const SAApplyArgument = @"--apply-welcome";

NSString *const SARootBeginLine = @"begin";

NSString *const SARequestPassword = @"Password";
NSString *const SARequestTurnOffRemoteLogin = @"TurnOffRemoteLogin";
NSString *const SARequestKeyboardLayout = @"KeyboardLayout";
NSString *const SARequestKeyboardVariant = @"KeyboardVariant";

NSString *SAWelcomeMarkerPath(NSString *home)
{
    return [home stringByAppendingPathComponent:@"Library/Preferences/.SetupAssistantDone"];
}

NSDictionary *SAAccountRecord(NSDictionary *users, NSString *name)
{
    if (![users isKindOfClass:[NSDictionary class]] || [name length] == 0) {
        return nil;
    }
    id record = [users objectForKey:name];
    return [record isKindOfClass:[NSDictionary class]] ? record : nil;
}

BOOL SAAccountHasNoPassword(NSDictionary *users, NSString *name)
{
    id noPassword = [SAAccountRecord(users, name) objectForKey:@"noPassword"];
    return [noPassword respondsToSelector:@selector(boolValue)] && [noPassword boolValue];
}

NSString *SAAccountDisplayName(NSDictionary *users, NSString *name)
{
    id realName = [SAAccountRecord(users, name) objectForKey:@"realName"];
    if ([realName isKindOfClass:[NSString class]] && [realName length] > 0) {
        return realName;
    }
    return name;
}

BOOL SAWelcomeNeededAtLogin(NSDictionary *users, NSString *name, BOOL markerExists)
{
    /* An account that has a password was set up by somebody already; a
     * second account made later is never greeted as a new system. */
    return !markerExists && SAAccountHasNoPassword(users, name);
}

SAPasswordState SAPasswordStateFor(NSString *password, NSString *verify)
{
    NSUInteger typed = [password length];
    NSUInteger verified = [verify length];

    if (typed == 0 && verified == 0) {
        return SAPasswordSkipped;
    }
    /* dscli reads the password as one line. */
    NSCharacterSet *breaks = [NSCharacterSet newlineCharacterSet];
    if ([password rangeOfCharacterFromSet:breaks].location != NSNotFound) {
        return SAPasswordUnusable;
    }
    if (verified == 0) {
        return SAPasswordIncomplete;
    }
    return [password isEqualToString:verify] ? SAPasswordReady : SAPasswordMismatch;
}

BOOL SAIsKeyboardName(NSString *name)
{
    if (![name isKindOfClass:[NSString class]] || [name length] == 0 || [name length] > 64) {
        return NO;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-()"];
    return [allowed isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:name]];
}

NSArray *SARootSteps(NSDictionary *request, NSString *user)
{
    if (![request isKindOfClass:[NSDictionary class]] || [user length] == 0) {
        return nil;
    }
    NSSet *known = [NSSet setWithObjects:SARequestPassword, SARequestTurnOffRemoteLogin,
                                         SARequestKeyboardLayout, SARequestKeyboardVariant, nil];
    for (id key in request) {
        if (![known containsObject:key]) {
            return nil;
        }
    }

    NSMutableArray *steps = [NSMutableArray array];

    id layout = [request objectForKey:SARequestKeyboardLayout];
    id variant = [request objectForKey:SARequestKeyboardVariant];
    if (layout != nil) {
        if (!SAIsKeyboardName(layout)) {
            return nil;
        }
        if (variant != nil && !([variant isKindOfClass:[NSString class]]
                                && ([variant length] == 0 || SAIsKeyboardName(variant)))) {
            return nil;
        }
        [steps addObject:@{@"name": @"keyboard", @"layout": layout,
                           @"variant": variant != nil ? variant : @""}];
    } else if (variant != nil) {
        return nil;
    }

    id remote = [request objectForKey:SARequestTurnOffRemoteLogin];
    if (remote != nil) {
        if (![remote respondsToSelector:@selector(boolValue)]) {
            return nil;
        }
        if ([remote boolValue]) {
            [steps addObject:@{@"name": @"remote-login",
                               @"command": @[SASharingHelper, @"ssh-stop"]}];
        }
    }

    id password = [request objectForKey:SARequestPassword];
    if (password != nil) {
        if (![password isKindOfClass:[NSString class]]
            || SAPasswordStateFor(password, password) != SAPasswordReady) {
            return nil;
        }
        [steps addObject:@{@"name": @"password",
                           @"command": @[SADirectoryTool, @"user", @"passwd", user, @"--no-prompt"],
                           @"input": password}];
    }
    return steps;
}

NSSet *SADoneSteps(NSString *output)
{
    NSMutableSet *done = [NSMutableSet set];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"done "]) {
            [done addObject:[line substringFromIndex:5]];
        }
    }
    return done;
}

static NSArray *SAReportLines(NSString *output)
{
    NSMutableArray *lines = [NSMutableArray array];
    NSCharacterSet *blank = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:blank];
        if ([trimmed length] > 0) {
            [lines addObject:trimmed];
        }
    }
    return lines;
}

BOOL SARootRunStarted(NSString *output)
{
    return [SAReportLines(output) containsObject:SARootBeginLine];
}

NSArray *SARootProblems(NSString *output)
{
    NSMutableArray *problems = [NSMutableArray array];
    for (NSString *line in SAReportLines(output)) {
        if (![line isEqualToString:SARootBeginLine] && ![line hasPrefix:@"done "]) {
            [problems addObject:line];
        }
    }
    return problems;
}
