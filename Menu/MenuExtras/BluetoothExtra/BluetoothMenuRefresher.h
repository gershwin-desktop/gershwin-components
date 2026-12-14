/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BluetoothBackend.h"

@class BluetoothMenuState;

/* Reads the stack for the menu extra. Every backend call runs a tool and
   blocks, and the extra lives in Menu, whose main thread draws every menu
   bar; so the reading runs on a queue of its own, and asks made while one
   runs are answered by that one. */
@interface BluetoothMenuRefresher : NSObject

- (instancetype)initWithBackend:(id<BluetoothBackend>)backend;

/* Called on the main thread with each finished reading. */
- (void)setUpdateHandler:(void (^)(BluetoothMenuState *state))handler;

- (void)refresh;

/* Switches the radio on the reading queue, then reads again, so the menu
   ends with the state after the switch. */
- (void)setPowered:(BOOL)powered;

@end
