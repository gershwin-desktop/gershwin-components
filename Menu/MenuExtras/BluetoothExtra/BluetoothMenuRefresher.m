/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothMenuRefresher.h"
#import "BluetoothMenuState.h"

@implementation BluetoothMenuRefresher
{
    id<BluetoothBackend> _backend;
    dispatch_queue_t _queue;
    void (^_updateHandler)(BluetoothMenuState *);
    /* Only touched on the main thread. */
    BOOL _reading;
}

- (instancetype)initWithBackend:(id<BluetoothBackend>)backend
{
    if ((self = [super init])) {
        _backend = backend;
        _queue = dispatch_queue_create("io.github.gershwin-desktop.menuextra.bluetooth", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)setUpdateHandler:(void (^)(BluetoothMenuState *state))handler
{
    _updateHandler = [handler copy];
}

- (void)refresh
{
    if (_reading) {
        return;
    }
    _reading = YES;
    id<BluetoothBackend> backend = _backend;
    dispatch_async(_queue, ^{
        BluetoothMenuState *state;
        @autoreleasepool {
            /* In this order: the NextBSD backend takes the battery levels
               from the status output it reads for the adapter. */
            BluetoothAdapterState *adapter = [backend adapterState];
            NSArray *devices = [backend knownDevices];
            state = [BluetoothMenuState stateWithAdapter:adapter devices:devices];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_reading = NO;
            if (self->_updateHandler != nil) {
                self->_updateHandler(state);
            }
        });
    });
}

@end
