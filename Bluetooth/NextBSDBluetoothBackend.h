/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothBackend.h"

@class BluetoothCommandResult;

/* NextBSD's bluetoothd, through its bluetooth(8) command.

   bluetoothd serves the Mach service org.nextbsd.bluetooth, and bluetooth(8)
   is its client. No Gershwin process speaks Mach, by design, and
   bluetooth(8) is the interface NextBSD documents for the desktop: it prints
   tables and "key: value" lines, and "pair --no-prompt" ends with a
   machine-readable line and exit status 3 when the user must answer, which
   "confirm" then sends. So this backend needs nothing from NextBSD to
   build, and builds on every system. */
@interface NextBSDBluetoothBackend : NSObject <BluetoothBackend>
{
    NSString *toolPath;
    /* Whole names from "device", by address: the tables cut names, and
       asking for each row on every poll would cost a run per device. */
    NSMutableDictionary *fullNames;
    /* The batteries the last "status" printed, by address. */
    NSDictionary *lastBatteries;
}

/* Whether this is NextBSD, or a system with its bluetooth(8). */
+ (BOOL)isSupportedSystem;

/* The installed bluetooth(8). */
- (id)init;
/* Another program with the same interface, for tests. */
- (id)initWithToolPath:(NSString *)path;

@end

/* For NetBSDBluetoothBackend, whose tool has the same command line. */
@interface NextBSDBluetoothBackend (Running)

/* Runs one verb and logs a failure. */
- (BluetoothCommandResult *)run:(NSArray *)arguments timeout:(NSTimeInterval)timeout;
/* How -run:timeout: starts the tool; a subclass can put a program in
   front of it. */
- (BluetoothCommandResult *)runToolAtPath:(NSString *)path
                                arguments:(NSArray *)arguments
                                  timeout:(NSTimeInterval)timeout;
/* nil on success, else what the tool said, or fallback. */
- (NSString *)errorOf:(BluetoothCommandResult *)result fallback:(NSString *)fallback;

@end
