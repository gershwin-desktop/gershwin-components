/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "WindowsPreferences.h"

NSString * const WindowsPreferencesDomain = @"WindowManager";
NSString * const WindowsPreferencesSnapKey = @"URSWindowSnapEnabled";
NSString * const WindowsPreferencesSnapChangedNotification =
    @"io.github.gershwin-desktop.WindowManager.SnapChanged";

@implementation WindowsPreferences

+ (BOOL)snapEnabledInSettings:(NSDictionary *)settings
{
    id value = [settings objectForKey:WindowsPreferencesSnapKey];
    return value == nil || [value boolValue];
}

+ (NSDictionary *)settings:(NSDictionary *)settings withSnapEnabled:(BOOL)enabled
{
    NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithDictionary:settings];
    [copy setObject:[NSNumber numberWithBool:enabled] forKey:WindowsPreferencesSnapKey];
    return copy;
}

+ (NSDictionary *)storedSettings
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    return [defaults persistentDomainForName:WindowsPreferencesDomain];
}

+ (void)storeSettings:(NSDictionary *)settings
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setPersistentDomain:settings forName:WindowsPreferencesDomain];
    [defaults synchronize];
}

+ (void)announceSnapEnabled:(BOOL)enabled
{
    NSDictionary *info = [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:enabled]
                                                     forKey:WindowsPreferencesSnapKey];
    [[NSDistributedNotificationCenter defaultCenter]
        postNotificationName:WindowsPreferencesSnapChangedNotification
                      object:nil
                    userInfo:info
          deliverImmediately:YES];
}

@end
