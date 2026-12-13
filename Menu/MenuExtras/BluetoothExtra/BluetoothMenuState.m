/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothMenuState.h"

@interface BluetoothMenuState ()
@property (nonatomic, readwrite, copy) NSString *statusTitle;
@property (nonatomic, readwrite, copy) NSArray *detailLines;
@property (nonatomic, readwrite, copy) NSArray *deviceTitles;
@property (nonatomic, readwrite, copy) NSString *iconName;
@property (nonatomic, readwrite) BOOL powered;
@end

@implementation BluetoothMenuState

+ (BluetoothMenuState *)stateWithStatus:(NSString *)status reason:(NSString *)reason
{
    BluetoothMenuState *state = [[BluetoothMenuState alloc] init];
    state.statusTitle = status;
    state.detailLines = [reason length] > 0 ? [reason componentsSeparatedByString:@"\n"] : @[];
    state.deviceTitles = @[];
    state.iconName = @"bluetooth-off";
    return state;
}

+ (BluetoothMenuState *)checkingState
{
    return [self stateWithStatus:@"Bluetooth: Checking..." reason:nil];
}

+ (BluetoothMenuState *)stateWithAdapter:(BluetoothAdapterState *)adapter
                                 devices:(NSArray *)devices
{
    if (adapter == nil) {
        return [self stateWithStatus:@"Bluetooth: No Controller" reason:nil];
    }
    if ([adapter unavailableReason] != nil) {
        return [self stateWithStatus:@"Bluetooth: Unavailable" reason:[adapter unavailableReason]];
    }
    if ([adapter note] != nil) {
        return [self stateWithStatus:@"Bluetooth: Not Ready" reason:[adapter note]];
    }
    if (![adapter powered]) {
        /* The device list may still say connected for a moment after the
           radio went off; the radio is what counts. */
        return [self stateWithStatus:@"Bluetooth: Off" reason:nil];
    }

    BluetoothMenuState *state = [self stateWithStatus:@"Bluetooth: On" reason:nil];
    NSMutableArray *titles = [NSMutableArray array];
    for (BluetoothDevice *device in devices) {
        if ([device connected]) {
            [titles addObject:[device menuTitle]];
        }
    }
    state.deviceTitles = titles;
    state.powered = YES;
    state.iconName = [titles count] > 0 ? @"bluetooth-connected" : @"bluetooth";
    return state;
}

@end
