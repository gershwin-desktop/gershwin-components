/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothBackend.h"

/* BlueZ, through bluetoothctl: Linux, and any other system that has it. */
@interface BlueZBackend : NSObject <BluetoothBackend>
{
    NSString *toolPath;
}

/* Whether bluetoothctl is installed. */
+ (BOOL)isInstalled;

@end
