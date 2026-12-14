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
@property (nonatomic, readwrite) BOOL canTogglePower;
@end

@implementation BluetoothMenuState

+ (BluetoothMenuState *)stateWithStatus:(NSString *)status reason:(NSString *)reason
{
    BluetoothMenuState *state = [[BluetoothMenuState alloc] init];
    state.statusTitle = status;
    state.detailLines = [reason length] > 0 ? [reason componentsSeparatedByString:@"\n"] : @[];
    state.deviceTitles = @[];
    /* Dimmed, not struck through: struck through means the user turned
       the radio off, which these states are not. */
    state.iconName = @"bluetooth-disabled";
    return state;
}

+ (BluetoothMenuState *)checkingState
{
    return [self stateWithStatus:NSLocalizedString(@"Bluetooth: Checking...", @"Bluetooth extra: status line") reason:nil];
}

+ (BluetoothMenuState *)stateWithAdapter:(BluetoothAdapterState *)adapter
                                 devices:(NSArray *)devices
{
    if (adapter == nil) {
        return [self stateWithStatus:NSLocalizedString(@"Bluetooth: No Controller", @"Bluetooth extra: status line") reason:nil];
    }
    if ([adapter unavailableReason] != nil) {
        return [self stateWithStatus:NSLocalizedString(@"Bluetooth: Unavailable", @"Bluetooth extra: status line") reason:[adapter unavailableReason]];
    }
    if ([adapter note] != nil) {
        return [self stateWithStatus:NSLocalizedString(@"Bluetooth: Not Ready", @"Bluetooth extra: status line") reason:[adapter note]];
    }
    if (![adapter powered]) {
        /* The device list may still say connected for a moment after the
           radio went off; the radio is what counts. */
        BluetoothMenuState *off = [self stateWithStatus:
            NSLocalizedString(@"Bluetooth: Off", @"Bluetooth extra: status line") reason:nil];
        off.iconName = @"bluetooth-off";
        off.canTogglePower = YES;
        return off;
    }

    BluetoothMenuState *state = [self stateWithStatus:NSLocalizedString(@"Bluetooth: On", @"Bluetooth extra: status line") reason:nil];
    NSMutableArray *titles = [NSMutableArray array];
    for (BluetoothDevice *device in devices) {
        if ([device connected]) {
            [titles addObject:[device menuTitle]];
        }
    }
    state.deviceTitles = titles;
    state.powered = YES;
    state.canTogglePower = YES;
    state.iconName = [titles count] > 0 ? @"bluetooth-connected" : @"bluetooth";
    return state;
}

@end
