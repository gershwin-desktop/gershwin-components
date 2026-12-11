/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Turns the text of the hardware tools into the label and value rows the
 * detail list shows (each row an array of two strings). Foundation only and
 * free of side effects, so it can be tested with captured output. */
@interface SPToolOutput : NSObject

/* "lspci -mm": one row per device, the device class as the label and the
 * vendor, device and slot as the value. */
+ (NSArray *)pciRowsFromLspciMachineOutput:(NSString *)text;

/* "xrandr --query": a row for the screen, then each connected output with
 * its resolution, whether it is the main display, its refresh rate and its
 * size, as far as xrandr knows them. */
+ (NSArray *)displayRowsFromXrandrOutput:(NSString *)text;

/* NextBSD's "bluetooth status", standard error included, and the
 * command's exit status: the service, the first controller (name, address,
 * transport, power, discoverable, features), firmware, and how many devices
 * are paired and connected. A command that cannot reach bluetoothd says so
 * and exits 1, which reads as the service not running. */
+ (NSArray *)bluetoothRowsFromNextBSDStatus:(NSString *)text exitStatus:(int)status;

@end
