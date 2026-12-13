/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * NextBSD Network Backend
 *
 * On NextBSD, wland(8) owns the WLAN interfaces and ipconfigd(8) the
 * addresses, as their counterparts do on Darwin.  This backend asks them
 * instead of doing their work: WLAN through wlan(8), state from configd
 * through scutil(8), the configuration of network services from
 * preferences.plist, changed with scutil --prefs and scutil --net.
 */

#import "NetworkBackend.h"

@interface NextBSDNetworkBackend : NSObject <NetworkBackend>
{
    id<NetworkBackendDelegate> delegate;
    NSString *wlanPath;
    NSString *scutilPath;
    NSString *sudoPath;
    NSString *preferencesPath;

    /* What the last refresh found; guarded by @synchronized (self),
       because the WLAN menu extra asks from a background queue. */
    NSArray *cachedInterfaces;
    NSArray *cachedServices;
    NSDictionary *cachedAirPort;     /* device -> AirPort state */
    NSString *primaryDevice;
    NSArray *lastScan;

    /* gershwin-network-change, which reports
       com.apple.system.config.network_change: libnotify must not be
       loaded into a GNUstep process. */
    NSTask *watchTask;
    NSPipe *watchInput;
}

@property (assign) id<NetworkBackendDelegate> delegate;

/* Whether this runs on NextBSD, without starting a process. */
+ (BOOL)isSupportedSystem;

@end
