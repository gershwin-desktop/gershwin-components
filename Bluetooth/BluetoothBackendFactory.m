/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothBackend.h"
#import "BlueZBackend.h"
#import "NetBSDBluetoothBackend.h"
#import "NextBSDBluetoothBackend.h"

/* Read explicitly: the pane runs inside hosts such as System Preferences,
   whose own defaults domain is not ours to use. "Backend" ("bluez",
   "netbsd" or "nextbsd") overrides the choice by system, and "NextBSDTool" names a
   program to use as bluetooth(8), so the NextBSD backend can be tried
   against a stand-in where NextBSD is not at hand. */
static NSString * const BluetoothDefaultsDomain = @"io.github.gershwin-desktop.Bluetooth";

@implementation BluetoothBackendFactory

+ (id<BluetoothBackend>)backendForThisSystem
{
    NSDictionary *defaults = [[NSUserDefaults standardUserDefaults]
                              persistentDomainForName:BluetoothDefaultsDomain];
    NSString *requested = [defaults objectForKey:@"Backend"];
    NSString *tool = [defaults objectForKey:@"NextBSDTool"];
    if (![requested isKindOfClass:[NSString class]]) {
        requested = nil;
    }
    if (![tool isKindOfClass:[NSString class]] || [tool length] == 0) {
        tool = nil;
    }

    if (requested != nil ? [requested isEqualToString:@"netbsd"]
                         : [NetBSDBluetoothBackend isSupportedSystem]) {
        return [[[NetBSDBluetoothBackend alloc] init] autorelease];
    }

    BOOL nextBSD = requested != nil ? [requested isEqualToString:@"nextbsd"]
                                    : [NextBSDBluetoothBackend isSupportedSystem];
    if (nextBSD) {
        if (tool != nil) {
            return [[[NextBSDBluetoothBackend alloc] initWithToolPath:tool] autorelease];
        }
        return [[[NextBSDBluetoothBackend alloc] init] autorelease];
    }
    return [[[BlueZBackend alloc] init] autorelease];
}

@end
