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
    /* A reading under way began before the radio was switched, so
       another one follows it. */
    BOOL _readAgain;
}

- (instancetype)initWithBackend:(id<BluetoothBackend>)backend
{
    if ((self = [super init])) {
        _backend = backend;
        _queue = dispatch_queue_create("io.github.gershwin-desktop.statusitem.bluetooth", DISPATCH_QUEUE_SERIAL);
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
            /* The devices are only shown while the radio is on, and asking
               for them runs a tool once per known device. */
            BOOL usable = adapter != nil && [adapter unavailableReason] == nil
                && [adapter note] == nil && [adapter powered];
            NSArray *devices = usable ? [backend knownDevices] : nil;
            state = [BluetoothMenuState stateWithAdapter:adapter devices:devices];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_reading = NO;
            if (self->_updateHandler != nil) {
                self->_updateHandler(state);
            }
            if (self->_readAgain) {
                self->_readAgain = NO;
                [self refresh];
            }
        });
    });
}

- (void)setPowered:(BOOL)powered
{
    id<BluetoothBackend> backend = _backend;
    dispatch_async(_queue, ^{
        if (![backend setPowered:powered]) {
            NSLog(@"BluetoothExtra: could not turn Bluetooth %@", powered ? @"on" : @"off");
        }
    });
    if (_reading) {
        _readAgain = YES;
    } else {
        [self refresh];
    }
}

@end
