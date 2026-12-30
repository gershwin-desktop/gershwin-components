/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BluetoothModels.h"

/* One Bluetooth stack as the pane sees it. Each system has its own (BlueZ
   on Linux, bluetoothd on NextBSD, netbt on NetBSD), and each is driven through its own
   command line tool, so the pane holds no system-specific code.

   Every method except the first four runs a tool and blocks; the pane calls
   them on one serial queue, never on the main thread, so they need not be
   thread safe among themselves. */
@protocol BluetoothBackend <NSObject>

/* Whether the tool this backend drives is there. */
- (BOOL)toolsInstalled;
/* Whether the tool is a package OnDemand can install, rather than part of
   the base system. */
- (BOOL)toolsInstallable;
/* What the pane calls the "trusted" setting of a device. */
- (NSString *)trustSettingName;
- (NSString *)trustActionTitleForTrusted:(BOOL)trusted;

/* nil when there is no controller; a state with only unavailableReason
   set when the stack itself cannot be reached. */
- (BluetoothAdapterState *)adapterState;
/* The devices the stack remembers; paired ones have paired set. */
- (NSArray *)knownDevices;

- (BOOL)setPowered:(BOOL)powered;
- (BOOL)setDiscoverable:(BOOL)discoverable;

/* Discovers nearby devices for about the given time, then returns them. */
- (NSArray *)scanForDevices:(NSTimeInterval)seconds;

/* Starts pairing and follows it until it succeeds, fails or needs the
   user; with NeedsAnswer or WaitingForDevice, the pane asks or tells the
   user and then calls -continuePairingWithDevice:reply:. */
- (BluetoothPairingStep *)pairDevice:(NSString *)address;
/* reply is "yes" for a number to compare or a question to allow, the
   passkey or PIN typed, or nil when the user types the passkey on the
   device itself. */
- (BluetoothPairingStep *)continuePairingWithDevice:(NSString *)address
                                               step:(BluetoothPairingStep *)step
                                              reply:(NSString *)reply;

/* The user said no or closed the question: the device is told no where
   the stack allows it, and the pairing ends. Returns the failed step. */
- (BluetoothPairingStep *)cancelPairingWithDevice:(NSString *)address
                                             step:(BluetoothPairingStep *)step;

/* Ends whatever the backend keeps running (a pairing session); called on
   the backend queue when the pane goes away. */
- (void)shutdown;

/* nil on success, else a message for the status line. */
- (NSString *)connectDevice:(NSString *)address;
- (NSString *)disconnectDevice:(NSString *)address;
- (NSString *)removeDevice:(NSString *)address;
- (NSString *)setDevice:(NSString *)address trusted:(BOOL)trusted;

@end

@interface BluetoothBackendFactory : NSObject

/* The backend for the running system; never nil, a backend whose tools are
   missing says so through -toolsInstalled. */
+ (id<BluetoothBackend>)backendForThisSystem;

@end
