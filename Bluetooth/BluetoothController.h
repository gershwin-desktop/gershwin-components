/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <dispatch/dispatch.h>
#import "BluetoothBackend.h"

@interface BluetoothController : NSObject <NSTableViewDataSource, NSTableViewDelegate>
{
    id<BluetoothBackend> backend;
    /* Every backend call goes through this one queue, so two tool runs
       never race each other and the main thread never waits on a tool. */
    dispatch_queue_t backendQueue;
    BOOL queryInFlight;

    NSView *mainView;
    NSView *controlsView;
    NSTextField *unavailableLabel;
    NSButton *installButton;

    NSButton *powerCheckbox;
    NSButton *discoverableCheckbox;

    NSTableView *devicesTable;
    NSScrollView *devicesScrollView;
    NSArray *pairedDevices;
    NSArray *discoveredDevices;

    NSTextField *deviceInfoLabel;
    NSTextField *detailType;
    NSTextField *detailAddress;
    NSTextField *detailPaired;
    NSTextField *detailConnected;
    NSTextField *detailTrustedLabel;
    NSTextField *detailTrusted;
    NSButton *pairButton;
    NSButton *connectButton;
    NSButton *disconnectButton;
    NSButton *trustButton;
    NSButton *removeButton;
    NSButton *scanButton;
    NSProgressIndicator *scanSpinner;

    NSTextField *statusLabel;
}

- (NSView *)createMainView;
/* Reads everything again, forgetting the last scan's devices. */
- (void)refreshFromSystem;
/* Reads the adapter and the devices, unless an operation is running. */
- (void)pollDevices;
- (IBAction)settingChanged:(id)sender;

@end
