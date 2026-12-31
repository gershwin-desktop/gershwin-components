/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SAWelcomeRules.h"

#include <errno.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
#include <errno.h>
#include <string.h>
#include <unistd.h>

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
NSString *const SARequestTimeZone = @"TimeZone";

NSString *const SAZoneInfoDirectory = @"/usr/share/zoneinfo";
NSString *const SAZoneTablePath = @"/usr/share/zoneinfo/zone.tab";
NSString *const SACountryTablePath = @"/usr/share/zoneinfo/iso3166.tab";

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

NSTimeInterval SAWelcomeAdvanceDelay(NSTimeInterval musicDuration)
{
    return MAX(musicDuration - 3.0, 0.0);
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

BOOL SAIsTimeZoneName(NSString *name)
{
    if (![name isKindOfClass:[NSString class]] || [name length] == 0 || [name length] > 64) {
        return NO;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+/"];
    if (![allowed isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:name]]) {
        return NO;
    }
    /* Each part a name, so the path stays inside the database. */
    for (NSString *part in [name componentsSeparatedByString:@"/"]) {
        if ([part length] == 0 || [part hasPrefix:@"."] || [part hasPrefix:@"-"]) {
            return NO;
        }
    }
    return YES;
}

/* Degrees of a zone.tab coordinate part: sign, then degrees (two digits
 * for latitude, three for longitude), minutes and maybe seconds. */
static BOOL SAZoneDegrees(NSString *text, NSUInteger degreeDigits, double *degrees)
{
    NSUInteger length = [text length];
    if (length != 1 + degreeDigits + 2 && length != 1 + degreeDigits + 4) {
        return NO;
    }
    unichar sign = [text characterAtIndex:0];
    if (sign != '+' && sign != '-') {
        return NO;
    }
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    for (NSUInteger i = 1; i < length; i++) {
        if (![digits characterIsMember:[text characterAtIndex:i]]) {
            return NO;
        }
    }
    double value = [[text substringWithRange:NSMakeRange(1, degreeDigits)] doubleValue]
        + [[text substringWithRange:NSMakeRange(1 + degreeDigits, 2)] doubleValue] / 60.0;
    if (length == 1 + degreeDigits + 4) {
        value += [[text substringWithRange:NSMakeRange(3 + degreeDigits, 2)] doubleValue] / 3600.0;
    }
    *degrees = sign == '-' ? -value : value;
    return YES;
}

NSArray *SAZoneTableEntries(NSString *text)
{
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"#"]) {
            continue;
        }
        NSArray *fields = [line componentsSeparatedByString:@"\t"];
        if ([fields count] < 3) {
            continue;
        }
        NSString *country = [fields objectAtIndex:0];
        NSString *place = [fields objectAtIndex:1];
        NSString *zone = [fields objectAtIndex:2];
        /* The latitude ends where the longitude's sign starts. */
        NSUInteger split = NSNotFound;
        for (NSUInteger i = 1; i < [place length]; i++) {
            unichar c = [place characterAtIndex:i];
            if (c == '+' || c == '-') {
                split = i;
                break;
            }
        }
        double latitude, longitude;
        if ([country length] != 2 || !SAIsTimeZoneName(zone) || split == NSNotFound
            || !SAZoneDegrees([place substringToIndex:split], 2, &latitude)
            || !SAZoneDegrees([place substringFromIndex:split], 3, &longitude)) {
            continue;
        }
        [entries addObject:@{@"zone": zone, @"country": country,
                             @"latitude": @(latitude), @"longitude": @(longitude)}];
    }
    return entries;
}

NSDictionary *SACountryNames(NSString *text)
{
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByString:@"\t"];
        if ([line hasPrefix:@"#"] || [fields count] != 2 || [[fields objectAtIndex:0] length] != 2
            || [[fields objectAtIndex:1] length] == 0) {
            continue;
        }
        [names setObject:[fields objectAtIndex:1] forKey:[fields objectAtIndex:0]];
    }
    return names;
}

NSString *SAProgramInPath(NSString *name, NSString *searchPath)
{
    NSMutableArray *directories = [NSMutableArray array];
    for (NSString *directory in [searchPath componentsSeparatedByString:@":"]) {
        if ([directory hasPrefix:@"/"]) {
            [directories addObject:directory];
        }
    }
    [directories addObjectsFromArray:@[@"/usr/bin", @"/bin", @"/usr/local/bin", @"/usr/pkg/bin"]];
    NSFileManager *files = [NSFileManager defaultManager];
    for (NSString *directory in directories) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        BOOL isDirectory = NO;
        if ([files fileExistsAtPath:path isDirectory:&isDirectory] && !isDirectory
            && [files isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

NSData *SARunInSession(NSString *program, NSArray *arguments, NSData *input, int *status)
{
    *status = -1;
    int in[2], out[2];
    if (pipe(in) != 0) {
        return nil;
    }
    if (pipe(out) != 0) {
        close(in[0]);
        close(in[1]);
        return nil;
    }
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, in[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&actions, out[1], STDOUT_FILENO);
    posix_spawn_file_actions_addclose(&actions, in[0]);
    posix_spawn_file_actions_addclose(&actions, in[1]);
    posix_spawn_file_actions_addclose(&actions, out[0]);
    posix_spawn_file_actions_addclose(&actions, out[1]);

    NSUInteger count = [arguments count];
    char **argv = calloc(count + 2, sizeof(char *));
    argv[0] = (char *)[program fileSystemRepresentation];
    for (NSUInteger i = 0; i < count; i++) {
        argv[i + 1] = (char *)[[arguments objectAtIndex:i] UTF8String];
    }
    pid_t pid = 0;
    int started = posix_spawn(&pid, [program fileSystemRepresentation], &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    free(argv);
    close(in[0]);
    close(out[1]);
    if (started != 0) {
        close(in[1]);
        close(out[0]);
        return nil;
    }

    /* The requests are far smaller than a pipe holds, so writing all of
     * it before reading cannot block for good. A program that does not
     * read it only makes write fail: the Foundation library ignores
     * SIGPIPE in every program. */
    const char *bytes = [input bytes];
    size_t left = [input length];
    while (left > 0) {
        ssize_t written = write(in[1], bytes, left);
        if (written < 0) {
            if (errno == EINTR) {
                continue;
            }
            break;
        }
        bytes += written;
        left -= (size_t)written;
    }
    close(in[1]);

    NSMutableData *output = [NSMutableData data];
    char buffer[4096];
    for (;;) {
        ssize_t got = read(out[0], buffer, sizeof(buffer));
        if (got > 0) {
            [output appendBytes:buffer length:(NSUInteger)got];
        } else if (got < 0 && errno == EINTR) {
            continue;
        } else {
            break;
        }
    }
    close(out[0]);

    int waited = 0;
    while (waitpid(pid, &waited, 0) < 0) {
        if (errno != EINTR) {
            return output;
        }
    }
    *status = WIFEXITED(waited) ? WEXITSTATUS(waited) : -1;
    return output;
}

NSString *SAZoneCityName(NSString *zone)
{
    return [[zone lastPathComponent] stringByReplacingOccurrencesOfString:@"_" withString:@" "];
}

NSString *SAInstallTimeZone(NSString *zone, NSString *root)
{
    if (!SAIsTimeZoneName(zone)) {
        return @"The time zone name is not valid.";
    }
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *target = [SAZoneInfoDirectory stringByAppendingPathComponent:zone];
    BOOL directory = NO;
    if (![files fileExistsAtPath:[root stringByAppendingPathComponent:target] isDirectory:&directory] || directory) {
        return [NSString stringWithFormat:@"The time zone %@ is not installed.", zone];
    }

    /* A new link renamed over the old one, so there is never a moment
     * without a time zone. */
    NSString *localtime = [root stringByAppendingPathComponent:@"etc/localtime"];
    NSString *temporary = [localtime stringByAppendingString:@".setup"];
    unlink([temporary fileSystemRepresentation]);
    if (symlink([target fileSystemRepresentation], [temporary fileSystemRepresentation]) != 0
        || rename([temporary fileSystemRepresentation], [localtime fileSystemRepresentation]) != 0) {
        unlink([temporary fileSystemRepresentation]);
        return [NSString stringWithFormat:@"The time zone could not be set: %s.", strerror(errno)];
    }

    /* Debian and its relatives read the name from etc/timezone, FreeBSD's
     * updates from var/db/zoneinfo. */
    NSData *name = [[zone stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    for (NSString *kept in @[@"etc/timezone", @"var/db/zoneinfo"]) {
        NSString *path = [root stringByAppendingPathComponent:kept];
        if ([files fileExistsAtPath:path] && ![name writeToFile:path atomically:YES]) {
            return [NSString stringWithFormat:@"%@ could not be written.", kept];
        }
    }
    return nil;
}

NSArray *SARootSteps(NSDictionary *request, NSString *user)
{
    if (![request isKindOfClass:[NSDictionary class]] || [user length] == 0) {
        return nil;
    }
    NSSet *known = [NSSet setWithObjects:SARequestPassword, SARequestTurnOffRemoteLogin,
                                         SARequestKeyboardLayout, SARequestKeyboardVariant,
                                         SARequestTimeZone, nil];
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

    id zone = [request objectForKey:SARequestTimeZone];
    if (zone != nil) {
        if (!SAIsTimeZoneName(zone)) {
            return nil;
        }
        [steps addObject:@{@"name": @"time-zone", @"zone": zone}];
    }

    id remote = [request objectForKey:SARequestTurnOffRemoteLogin];
    if (remote != nil) {
        if (![remote respondsToSelector:@selector(boolValue)]) {
            return nil;
        }
        if ([remote boolValue]) {
            // SFTP is served by sshd, but its mDNS announcement is stopped on
            // its own step so it never outlives the choice.
            [steps addObject:@{@"name": @"sftp-stop",
                               @"command": @[SASharingHelper, @"sftp-stop"]}];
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
