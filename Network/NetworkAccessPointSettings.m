/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NetworkAccessPointSettings.h"

#include <stdlib.h>

/* The OnDemand bundle's install method, looked up by name at run time:
   every GUI app loads that bundle, so the build need not depend on it. */
@protocol NetworkAccessPointOnDemand
+ (BOOL)installPackagesFromPlistAtPath:(NSString *)plistPath title:(NSString *)title;
@end

static NSString * const kDomain = @"io.github.gershwin-desktop.Network";
static NSString * const kNameKey = @"AccessPointName";
static NSString * const kPasswordKey = @"AccessPointPassword";

@implementation NetworkAccessPointSettings

/* Read fresh each time: the other process may have changed it. */
+ (NSDictionary *)stored
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    NSDictionary *domain = [defaults persistentDomainForName:kDomain];
    return domain ? domain : [NSDictionary dictionary];
}

+ (void)store:(NSDictionary *)values
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *domain = [[[self stored] mutableCopy] autorelease];
    [domain addEntriesFromDictionary:values];
    [defaults setPersistentDomain:domain forName:kDomain];
    [defaults synchronize];
}

+ (NSString *)name
{
    NSString *name = [[self stored] objectForKey:kNameKey];
    if ([self isValidName:name]) {
        return name;
    }
    return [self nameFromHostName:[[NSProcessInfo processInfo] hostName]];
}

+ (NSString *)password
{
    NSString *password = [[self stored] objectForKey:kPasswordKey];
    if ([self isAcceptablePassword:password]) {
        return password;
    }
    password = [self generatedPassword];
    [self store:[NSDictionary dictionaryWithObject:password forKey:kPasswordKey]];
    return password;
}

+ (void)setName:(NSString *)name password:(NSString *)password
{
    [self store:[NSDictionary dictionaryWithObjectsAndKeys:
        name, kNameKey, password, kPasswordKey, nil]];
}

+ (BOOL)isValidName:(NSString *)name
{
    if (![name isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSUInteger bytes = [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    return bytes >= 1 && bytes <= 32;
}

+ (BOOL)isValidPassword:(NSString *)password
{
    if (![password isKindOfClass:[NSString class]]
        || [password length] < 8 || [password length] > 63) {
        return NO;
    }
    for (NSUInteger i = 0; i < [password length]; i++) {
        unichar c = [password characterAtIndex:i];
        if (c < 0x20 || c > 0x7e) {
            return NO;
        }
    }
    return YES;
}

+ (BOOL)isAcceptablePassword:(NSString *)password
{
    return [password isKindOfClass:[NSString class]]
        && ([password length] == 0 || [self isValidPassword:password]);
}

+ (NSString *)generatedPassword
{
    static const char letters[] = "abcdefghijkmnopqrstuvwxyz23456789";
    const uint32_t count = sizeof(letters) - 1;
    NSMutableString *password = [NSMutableString string];
    for (int i = 0; i < 12; i++) {
        if (i > 0 && i % 4 == 0) {
            [password appendString:@"-"];
        }
        [password appendFormat:@"%c", letters[arc4random_uniform(count)]];
    }
    return password;
}

+ (BOOL)installPackagesFromBundle:(NSBundle *)bundle
{
    NSString *path = [bundle pathForResource:@"Dependencies-AccessPoint" ofType:@"plist"];
    Class<NetworkAccessPointOnDemand> onDemand =
        (Class<NetworkAccessPointOnDemand>)NSClassFromString(@"OnDemand");
    if (!path || onDemand == Nil) {
        NSLog(@"[Network] Cannot install what creating a network needs: %@",
              path ? @"OnDemand is not loaded" : @"Dependencies-AccessPoint.plist is missing");
        return NO;
    }
    return [onDemand installPackagesFromPlistAtPath:path title:@"Create Network"];
}

+ (NSString *)nameFromHostName:(NSString *)hostName
{
    NSString *name = [[hostName componentsSeparatedByString:@"."] objectAtIndex:0];
    if ([name length] == 0) {
        name = @"Gershwin";
    }
    while ([name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 32) {
        name = [name substringToIndex:[name length] - 1];
    }
    return name;
}

@end
