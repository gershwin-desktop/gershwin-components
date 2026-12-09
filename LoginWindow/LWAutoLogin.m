/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "LWAutoLogin.h"

#if !defined(__linux__) && !defined(__OpenBSD__)
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

NSString *const LWLocalUsersPath =
    @"/Local/Library/DirectoryServices/Users.plist";
/* /var/run because every supported OS empties it at boot; the boot identity
 * inside still guards the systems where it might survive. */
NSString *const LWAutoLoginMarkerPath = @"/var/run/LoginWindow.autologin";

static NSString *const LWAdminName = @"admin";

static BOOL LWRecordHasNoPassword(id record)
{
    if (![record isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    id noPassword = [record objectForKey:@"noPassword"];
    return [noPassword respondsToSelector:@selector(boolValue)]
        && [noPassword boolValue];
}

NSString *LWRulePrefillUser(NSDictionary *users)
{
    if (![users isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    if (!LWRecordHasNoPassword([users objectForKey:LWAdminName])) {
        return nil;
    }
    return LWAdminName;
}

NSString *LWRuleAutoLoginUser(NSDictionary *users)
{
    /* A second account means the machine is shared, and then a login prompt
     * is the right default. */
    if (![users isKindOfClass:[NSDictionary class]] || [users count] != 1) {
        return nil;
    }
    return LWRulePrefillUser(users);
}

BOOL LWFstabJoinsDirectory(NSString *fstab)
{
    NSCharacterSet *blanks = [NSCharacterSet whitespaceCharacterSet];
    for (NSString *line in [fstab componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:blanks];
        if ([trimmed length] == 0 || [trimmed hasPrefix:@"#"]) {
            continue;
        }
        NSMutableArray *fields = [NSMutableArray array];
        for (NSString *field in [trimmed componentsSeparatedByCharactersInSet:blanks]) {
            if ([field length] > 0) {
                [fields addObject:field];
            }
        }
        if ([fields count] >= 2 && [[fields objectAtIndex:1] isEqualToString:@"/Network"]) {
            return YES;
        }
    }
    return NO;
}

NSString *LWBootIdentity(void)
{
#ifdef __linux__
    NSString *bootId = [NSString stringWithContentsOfFile:@"/proc/sys/kernel/random/boot_id"
                                                 encoding:NSUTF8StringEncoding
                                                    error:NULL];
    return bootId ? [bootId stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
#elif defined(__OpenBSD__)
    /* OpenBSD has no boot identity and no sysctlbyname; its rc empties
     * /var/run at boot, which is what makes the marker per boot there. */
    return @"";
#else
    /* Not kern.boottime: ntpd steps the clock after boot and that value moves
     * with it, so the marker would stop matching and a later LoginWindow
     * restart would log in again. */
    unsigned char bootId[64];
    size_t length = sizeof(bootId);
    if (sysctlbyname("kern.boot_id", bootId, &length, NULL, 0) != 0) {
        return @"";
    }
    NSMutableString *hex = [NSMutableString stringWithCapacity:length * 2];
    for (size_t i = 0; i < length; i++) {
        [hex appendFormat:@"%02x", bootId[i]];
    }
    return hex;
#endif
}

BOOL LWAutoLoginDoneThisBoot(NSString *markerPath, NSString *bootIdentity)
{
    NSString *recorded = [NSString stringWithContentsOfFile:markerPath
                                                   encoding:NSUTF8StringEncoding
                                                      error:NULL];
    if (recorded == nil) {
        return NO;
    }
    return [recorded isEqualToString:bootIdentity];
}

BOOL LWRecordAutoLogin(NSString *markerPath, NSString *bootIdentity)
{
    return [bootIdentity writeToFile:markerPath
                          atomically:YES
                            encoding:NSUTF8StringEncoding
                               error:NULL];
}

NSString *LWSystemPrefillUser(void)
{
    return LWRulePrefillUser([NSDictionary dictionaryWithContentsOfFile:LWLocalUsersPath]);
}

NSString *LWSystemRuleAutoLoginUser(void)
{
    NSString *user = LWRuleAutoLoginUser(
        [NSDictionary dictionaryWithContentsOfFile:LWLocalUsersPath]);
    if (user == nil) {
        return nil;
    }
    NSString *fstab = [NSString stringWithContentsOfFile:@"/etc/fstab"
                                                encoding:NSUTF8StringEncoding
                                                   error:NULL];
    if (fstab && LWFstabJoinsDirectory(fstab)) {
        return nil;
    }
    if (LWAutoLoginDoneThisBoot(LWAutoLoginMarkerPath, LWBootIdentity())) {
        return nil;
    }
    return user;
}
