/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BluetoothModels.h"

/* Reads what bluetoothctl prints. Pure, so it is tested without BlueZ. */
@interface BlueZOutputParser : NSObject

/* bluetoothctl colors its interactive output even into a pipe. */
+ (NSString *)stringByRemovingTerminalEscapes:(NSString *)text;

/* "show": nil when it names no controller. */
+ (BluetoothAdapterState *)adapterStateFromShowOutput:(NSString *)text;

/* "Device <address> <name>" lines, from "devices" or from an interactive
   session's "[NEW] Device ..." lines; a device seen twice is listed once. */
+ (NSArray *)devicesFromDeviceLines:(NSString *)text;

/* "info <address>": its "Key: value" lines. */
+ (NSDictionary *)propertiesFromInfoOutput:(NSString *)text;

/* Sets what "info" says (paired, connected, trusted, kind, battery) on a
   device. */
+ (void)applyInfoProperties:(NSDictionary *)properties toDevice:(BluetoothDevice *)device;

@end
