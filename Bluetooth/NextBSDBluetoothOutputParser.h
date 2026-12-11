/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BluetoothModels.h"

/* Reads what NextBSD's bluetooth(8) prints. Pure, so it is tested on any
   system. Tables are taken as bytes: the tool pads and cuts its columns in
   bytes, so a name with non-ASCII letters would shift every later column
   if the line were cut in characters. */
@interface NextBSDBluetoothOutputParser : NSObject

/* "status": nil when the daemon reports no controller. */
+ (BluetoothAdapterState *)adapterStateFromStatusOutput:(NSString *)text;

/* The battery of each connected device that reports one, by address,
   from the "connected:" lines of "status". */
+ (NSDictionary *)batteriesFromStatusOutput:(NSString *)text;

/* A table with a header line, as "list" and "scan" print: one dictionary
   per row, keyed by the header's words; "<WORD> filled" is set when the
   field fills its column, so the tool may have cut it. Empty for "no paired devices" and
   "no devices found". */
+ (NSArray *)rowsFromTableOutput:(NSData *)output;

/* "list": the paired devices. */
+ (NSArray *)devicesFromListOutput:(NSData *)output;

/* "scan": the devices found, paired ones with paired set. */
+ (NSArray *)devicesFromScanOutput:(NSData *)output;

/* "device <device>": updates name, kind, paired, connected and battery. */
+ (void)applyDeviceOutput:(NSString *)text toDevice:(BluetoothDevice *)device;

/* The line "pair --no-prompt" prints when it exits with status 3:
   "address=<addr> method=<method> passkey=<digits> expires=<seconds>".
   nil when the line is not one; "expires" becomes the answer timeout. */
+ (BluetoothPairingStep *)pairingStepFromPromptLine:(NSString *)text;

/* Whether a failed run means bluetoothd is not there: bluetooth(8) says
   "cannot reach org.nextbsd.bluetooth ... is bluetoothd running?" when
   the Mach service has no server, and "RPC failed" when the daemon went
   away during the call. A daemon that runs always answers, even with no
   controller. */
+ (BOOL)errorOutputMeansServiceDown:(NSString *)text;

/* What the tool printed on standard error, as one sentence without the
   "bluetooth: verb:" prefix. */
+ (NSString *)messageFromErrorOutput:(NSString *)text;

/* The tool's lowercase kind names ("headphones", "hifi audio") as the
   pane shows kinds; nil for "-". */
+ (NSString *)kindFromToolKind:(NSString *)kind;

@end
