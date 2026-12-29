/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BluetoothModels.h"

/* What the Bluetooth status item shows for one reading of the stack.
   Foundation only, so it is tested without a display. */
@interface BluetoothMenuState : NSObject

/* adapter nil means there is no controller; devices are what the backend
   knows, of which only the connected ones are shown. */
+ (BluetoothMenuState *)stateWithAdapter:(BluetoothAdapterState *)adapter
                                 devices:(NSArray *)devices;
/* Before the first reading has come back. */
+ (BluetoothMenuState *)checkingState;

@property (nonatomic, readonly, copy) NSString *statusTitle;
/* Why the controller cannot be used, one menu line each; empty when it
   can. */
@property (nonatomic, readonly, copy) NSArray *detailLines;
/* The connected devices' menu titles, battery level included. */
@property (nonatomic, readonly, copy) NSArray *deviceTitles;
/* The menu bar image, one of Menu's icons. */
@property (nonatomic, readonly, copy) NSString *iconName;
@property (nonatomic, readonly) BOOL powered;
/* Whether the menu offers to turn the radio on or off: only a controller
   that is there and ready can be switched. */
@property (nonatomic, readonly) BOOL canTogglePower;

@end
