/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Bluetooth on the bar: an icon for the radio, and a menu with its state,
 * the connected devices and their battery, and turning the radio on or
 * off. */

#import "StatusItemRefresh.h"
#import "BluetoothBackend.h"
#import "BluetoothMenuRefresher.h"
#import "BluetoothMenuState.h"

/* Devices connect, disconnect and drain without the menu being opened;
   one reading (two tool runs) a minute keeps the icon close to the
   truth. */
static const NSTimeInterval BluetoothRefreshSeconds = 60.0;

@interface BluetoothStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* The stack; nil, or one without its tools, leaves the item out. */
- (id<BluetoothBackend>)createBackend;
- (void)showState:(BluetoothMenuState *)state;
@end

@implementation BluetoothStatusItem
{
    StatusItemRefresh *_refresher;
    BluetoothMenuRefresher *_stack;
    BluetoothMenuState *_state;
}

- (instancetype)init
{
    id<BluetoothBackend> backend = [self createBackend];
    /* Without the stack's tool there is nothing to show; the Bluetooth
       pane is where they are installed. */
    if (![backend toolsInstalled]) {
        return nil;
    }
    self = [super init];
    _item = StatusItemMake(self, @"Bluetooth");
    if (_item == nil) {
        return nil;
    }
    _stack = [[BluetoothMenuRefresher alloc] initWithBackend:backend];
    __weak BluetoothStatusItem *weakSelf = self;
    [_stack setUpdateHandler:^(BluetoothMenuState *state) {
        [weakSelf showState:state];
    }];
    [self showState:[BluetoothMenuState checkingState]];
    _refresher = [[StatusItemRefresh alloc] initWithItem:_item interval:BluetoothRefreshSeconds
                                                  action:^{ [weakSelf refresh]; }];
    return self;
}

- (void)dealloc
{
    [_stack setUpdateHandler:nil];
}

- (id<BluetoothBackend>)createBackend
{
    return [BluetoothBackendFactory backendForThisSystem];
}

/* A reading takes tool runs, off the main thread: an opening menu shows
   the last one, the next opening this one. */
- (void)refresh
{
    [_stack refresh];
}

- (void)showState:(BluetoothMenuState *)state
{
    _state = state;
    StatusItemShow(_item, nil, StatusItemImage([self class], [state iconName]), nil);
}

- (void)fillMenu:(NSMenu *)menu
{
    StatusItemAddLine(menu, [_state statusTitle], NULL, nil);
    for (NSString *line in [_state detailLines]) {
        StatusItemAddLine(menu, line, NULL, nil);
    }
    if ([_state powered]) {
        [menu addItem:[NSMenuItem separatorItem]];
        if ([[_state deviceTitles] count] == 0) {
            StatusItemAddLine(menu, NSLocalizedString(@"No Devices Connected",
                                                      @"Bluetooth extra: nothing connected"),
                              NULL, nil);
        }
        /* A device is where the person looks for more about it: the
           pane's detail panel. */
        for (NSString *title in [_state deviceTitles]) {
            NSMenuItem *device = StatusItemPreferencesItem(@"Bluetooth", @"");
            [device setTitle:title];
            [menu addItem:device];
        }
    }
    if ([_state canTogglePower]) {
        [menu addItem:[NSMenuItem separatorItem]];
        BOOL on = [_state powered];
        StatusItemAddLine(menu,
                          on ? NSLocalizedString(@"Turn Bluetooth Off", @"Bluetooth extra: turns the radio off")
                             : NSLocalizedString(@"Turn Bluetooth On", @"Bluetooth extra: turns the radio on"),
                          on ? @selector(turnBluetoothOff:) : @selector(turnBluetoothOn:), self);
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:StatusItemPreferencesItem(@"Bluetooth", NSLocalizedString(@"Bluetooth",
                                                     @"Menu extra: the name of the extra's pane"))];
}

- (void)turnBluetoothOn:(id)sender
{
    [_stack setPowered:YES];
}

- (void)turnBluetoothOff:(id)sender
{
    [_stack setPowered:NO];
}

@end
