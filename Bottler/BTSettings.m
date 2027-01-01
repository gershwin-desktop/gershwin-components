/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTSettings.h"

static NSString * const layersKey = @"Layers";
static NSString * const allUsersKey = @"LayersForAllUsers";

static BOOL isOn(NSString *key)
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    return [defaults objectForKey:key] == nil || [defaults boolForKey:key];
}

static void set(NSString *key, BOOL value)
{
    [[NSUserDefaults standardUserDefaults] setBool:value forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

@implementation BTSettings

+ (BOOL)canTurnLayersOff
{
#ifdef __linux__
    return YES;
#else
    return NO;
#endif
}

+ (BOOL)usesLayers
{
    return ![self canTurnLayersOff] || isOn(layersKey);
}

+ (void)setUsesLayers:(BOOL)usesLayers
{
    set(layersKey, usesLayers);
}

+ (BOOL)installsForAllUsers
{
    return isOn(allUsersKey);
}

+ (void)setInstallsForAllUsers:(BOOL)installsForAllUsers
{
    set(allUsersKey, installsForAllUsers);
}

@end
