/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothBackend.h"

@class BlueZSession;

/* BlueZ, through bluetoothctl: Linux, and any other system that has it. */
@interface BlueZBackend : NSObject <BluetoothBackend>
{
    NSString *toolPath;
    /* The bluetoothctl whose agent answers the pairing in progress. */
    BlueZSession *pairing;
    NSString *pairingAddress;
    NSString *shownPasskey;
}

/* Whether bluetoothctl is installed. */
+ (BOOL)isInstalled;

/* Another program with bluetoothctl's interface, for tests. */
- (id)initWithToolPath:(NSString *)path;

@end
