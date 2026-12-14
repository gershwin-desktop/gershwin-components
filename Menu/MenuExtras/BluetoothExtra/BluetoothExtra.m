/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothExtra.h"
#import "BluetoothBackend.h"
#import "BluetoothMenuRefresher.h"
#import "BluetoothMenuState.h"
#import "GSMenuExtraContext.h"

/* Devices connect, disconnect and drain without the menu being opened;
   this keeps the icon close to the truth at the cost of one reading (two
   tool runs) a minute. */
static const NSTimeInterval kRefreshInterval = 60.0;

@implementation BluetoothExtra
{
    GSMenuExtraContext *_context;
    id<BluetoothBackend> _backend;
    BluetoothMenuRefresher *_refresher;
    BluetoothMenuState *_state;
    NSTimer *_timer;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _backend = [BluetoothBackendFactory backendForThisSystem];
        _refresher = [[BluetoothMenuRefresher alloc] initWithBackend:_backend];
        _state = [BluetoothMenuState checkingState];
    }
    return self;
}

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

/* Only a file check: without the stack's tool there is nothing to show,
   and the Bluetooth pane is where the user installs it. */
- (BOOL)isCompatibleWithSystem
{
    return [_backend toolsInstalled];
}

- (BOOL)enabledByDefault
{
    return YES;
}

- (void)menuExtraDidLoad
{
    __weak BluetoothExtra *weakSelf = self;
    [_refresher setUpdateHandler:^(BluetoothMenuState *state) {
        [weakSelf showState:state];
    }];
    [_refresher refresh];
    _timer = [NSTimer scheduledTimerWithTimeInterval:kRefreshInterval
                                              target:self
                                            selector:@selector(refreshTimerFired:)
                                            userInfo:nil
                                             repeats:YES];
}

- (void)menuExtraWillUnload
{
    [_timer invalidate];
    _timer = nil;
    [_refresher setUpdateHandler:nil];
}

/* The menu that opens now shows the last reading; this one shows on the
   next open (an open menu is never rebuilt under the pointer). */
- (void)menuExtraWillOpenMenu
{
    [_refresher refresh];
}

- (void)refreshTimerFired:(NSTimer *)timer
{
    (void)timer;
    [_refresher refresh];
}

- (void)showState:(BluetoothMenuState *)state
{
    BOOL changed = ![[state statusTitle] isEqualToString:[_state statusTitle]]
        || ![[state detailLines] isEqualToArray:[_state detailLines]]
        || ![[state deviceTitles] isEqualToArray:[_state deviceTitles]]
        || ![[state iconName] isEqualToString:[_state iconName]];
    _state = state;
    if (changed) {
        [_context invalidatePresentation];
    }
}

#pragma mark - GSMenuExtra

- (NSMenuItem *)disabledItemWithTitle:(NSString *)title
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    [item setEnabled:NO];
    return item;
}

- (NSMenu *)menu
{
    NSMenu *m = [[NSMenu alloc] initWithTitle:@"Bluetooth"];
    [m setAutoenablesItems:NO];
    [m addItem:[self disabledItemWithTitle:[_state statusTitle]]];
    for (NSString *line in [_state detailLines]) {
        [m addItem:[self disabledItemWithTitle:line]];
    }
    if ([_state powered]) {
        [m addItem:[NSMenuItem separatorItem]];
        if ([[_state deviceTitles] count] == 0) {
            [m addItem:[self disabledItemWithTitle:
                NSLocalizedString(@"No Devices Connected", @"Bluetooth extra: nothing connected")]];
        }
        for (NSString *title in [_state deviceTitles]) {
            /* A device is where the user looks for more about it, which
               is the pane's detail panel. */
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                          action:@selector(openBluetoothPrefs:)
                                                   keyEquivalent:@""];
            [item setTarget:self];
            [m addItem:item];
        }
    }
    if ([_state canTogglePower]) {
        [m addItem:[NSMenuItem separatorItem]];
        NSMenuItem *toggle = [_state powered]
            ? [[NSMenuItem alloc] initWithTitle:
                  NSLocalizedString(@"Turn Bluetooth Off", @"Bluetooth extra: turns the radio off")
                                         action:@selector(turnBluetoothOff:)
                                  keyEquivalent:@""]
            : [[NSMenuItem alloc] initWithTitle:
                  NSLocalizedString(@"Turn Bluetooth On", @"Bluetooth extra: turns the radio on")
                                         action:@selector(turnBluetoothOn:)
                                  keyEquivalent:@""];
        [toggle setTarget:self];
        [m addItem:toggle];
    }
    [m addItem:[NSMenuItem separatorItem]];
    NSMenuItem *prefs = [[NSMenuItem alloc] initWithTitle:
        NSLocalizedString(@"Open Bluetooth Preferences...", @"Bluetooth extra: opens the Bluetooth preferences")
                                                   action:@selector(openBluetoothPrefs:)
                                            keyEquivalent:@""];
    [prefs setTarget:self];
    [m addItem:prefs];
    return m;
}

- (NSImage *)image
{
    return [NSImage imageNamed:[_state iconName]];
}

- (NSString *)title
{
    return @"";
}

#pragma mark - Actions

- (void)turnBluetoothOn:(id)sender
{
    (void)sender;
    [_refresher setPowered:YES];
}

- (void)turnBluetoothOff:(id)sender
{
    (void)sender;
    [_refresher setPowered:NO];
}

- (void)openBluetoothPrefs:(id)sender
{
    (void)sender;
    NSString *appPath = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"SystemPreferences"];
    NSString *execPath = [appPath stringByAppendingPathComponent:@"SystemPreferences"];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:execPath]) {
        execPath = [[NSBundle bundleWithPath:appPath] executablePath];
    }
    if (execPath == nil) {
        NSLog(@"BluetoothExtra: SystemPreferences not found");
        NSBeep();
        return;
    }
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:execPath];
    [task setArguments:@[@"Bluetooth"]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"BluetoothExtra: could not open the Bluetooth preferences: %@", e);
        NSBeep();
    }
}

@end
