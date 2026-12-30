/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothController.h"
#import "AppearanceMetrics.h"

/* The OnDemand bundle's install method, looked up by name at run time: every
   GUI app loads that bundle, so the build need not depend on its header. */
@protocol BluetoothOnDemand
+ (BOOL)installPackagesFromPlistAtPath:(NSString *)plistPath title:(NSString *)title;
@end

typedef NS_ENUM(NSInteger, BTOperation) {
    BTOperationIdle,
    BTOperationSwitching,
    BTOperationScanning,
    BTOperationPairing,
    BTOperationConnecting,
    BTOperationDisconnecting,
    BTOperationChangingDevice,
};

static const NSTimeInterval BTScanSeconds = 12.0;

/* The pane area System Preferences gives every pane. */
static const CGFloat BTPaneWidth = 640;
static const CGFloat BTPaneHeight = 440;
/* Wide enough for "Address:" and an LE random address with its suffix. */
static const CGFloat BTDetailWidth = 210;
static const CGFloat BTDetailKeyWidth = 70;
static const CGFloat BTDetailRowHeight = 18;
static const CGFloat BTStatusHeight = 18;
static const CGFloat BTListButtonWidth = 80;
/* The height an NSBox title takes from the box. */
static const CGFloat BTBoxTitleInset = 14;

/* The pane view. GNUstep makes a pane's view a few points wider than the
   window, which would push the right-hand details closer to the edge than
   the list is to the left one, so it takes its superview's bounds whenever
   it is put into a window; the autoresizing masks do the rest. */
@interface BluetoothMainView : NSView
@end

@implementation BluetoothMainView
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if ([self window] != nil && [self superview] != nil) {
        [self setFrame:[[self superview] bounds]];
    }
}
@end

@interface BluetoothController ()
- (void)queryBackendForgettingScan:(BOOL)forgetScan;
- (void)applyAdapterState:(BluetoothAdapterState *)state
                  devices:(NSArray *)devices
               forgetScan:(BOOL)forgetScan;
- (void)setAdapterAvailable:(BOOL)available reason:(NSString *)reason;
- (void)updateDetailForDevice:(BluetoothDevice *)dev;
- (void)updateButtonStates;
- (BOOL)beginOperation:(BTOperation)op status:(NSString *)status;
- (void)endOperationWithStatus:(NSString *)status;
- (void)updateStatus:(NSString *)message;
- (BluetoothDevice *)selectedDevice;
- (BOOL)isDiscoveredRow:(NSInteger)row;
- (void)handlePairingStep:(BluetoothPairingStep *)step device:(BluetoothDevice *)dev;
- (NSString *)askForPairingReply:(BluetoothPairingStep *)step device:(BluetoothDevice *)dev;
- (NSString *)promptForText:(NSString *)message title:(NSString *)title placeholder:(NSString *)placeholder;
@property (assign) BTOperation currentOperation;
@end

@implementation BluetoothController

@synthesize currentOperation = _currentOperation;

- (id)init
{
    self = [super init];
    if (self) {
        _currentOperation = BTOperationIdle;
        backend = [[BluetoothBackendFactory backendForThisSystem] retain];
        backendQueue = dispatch_queue_create("io.github.gershwin-desktop.Bluetooth.backend", NULL);
        pairedDevices = [[NSArray alloc] init];
        discoveredDevices = [[NSArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    /* After whatever still runs on the queue, end the backend's session.
       Should the app quit first, bluetoothctl sees its input close and
       quits by itself. */
    id<BluetoothBackend> be = backend;
    dispatch_async(backendQueue, ^{
        [be shutdown];
        [be release];
    });
    dispatch_release(backendQueue);
    [mainView release];
    [controlsView release];
    [unavailableLabel release];
    [installButton release];
    [powerCheckbox release];
    [discoverableCheckbox release];
    [devicesTable release];
    [devicesScrollView release];
    [pairedDevices release];
    [discoveredDevices release];
    [deviceInfoLabel release];
    [detailType release];
    [detailAddress release];
    [detailPaired release];
    [detailConnected release];
    [detailTrusted release];
    [detailBattery release];
    [pairButton release];
    [connectButton release];
    [disconnectButton release];
    [trustButton release];
    [removeButton release];
    [scanButton release];
    [scanSpinner release];
    [statusLabel release];
    [super dealloc];
}

#pragma mark - UI

- (NSBox *)groupBoxWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSBox *box = [[[NSBox alloc] initWithFrame:frame] autorelease];
    [box setTitle:title];
    [box setBoxType:NSBoxPrimary];
    [box setTitlePosition:NSAtTop];
    [box setBorderType:NSBezelBorder];
    return box;
}

- (NSView *)createMainView
{
    if (mainView) {
        return mainView;
    }

    /* Adapter presence is only known after asking the backend, which must
       not happen while the host merely loads the view (e.g. to index it for
       search), so every widget is always built and refreshFromSystem picks
       which of the two groups is visible. */
    const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat contentW = BTPaneWidth - 2 * side;
    const CGFloat checkH = METRICS_RADIO_BUTTON_SIZE;
    const CGFloat buttonH = METRICS_BUTTON_HEIGHT;

    mainView = [[BluetoothMainView alloc] initWithFrame:NSMakeRect(0, 0, BTPaneWidth, BTPaneHeight)];
    [mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    controlsView = [[NSView alloc] initWithFrame:[mainView bounds]];
    [controlsView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [mainView addSubview:controlsView];

    /* The message and its button sit together in the middle of the pane. */
    CGFloat messageH = 40;
    CGFloat messageY = floor((BTPaneHeight - messageH) / 2);
    unavailableLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(side, messageY, contentW, messageH)];
    [unavailableLabel setBezeled:NO];
    [unavailableLabel setEditable:NO];
    [unavailableLabel setSelectable:NO];
    [unavailableLabel setDrawsBackground:NO];
    [unavailableLabel setAlignment:NSCenterTextAlignment];
    [unavailableLabel setFont:[NSFont systemFontOfSize:13]];
    [unavailableLabel setTextColor:[NSColor grayColor]];
    [unavailableLabel setHidden:YES];
    [unavailableLabel setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
    [mainView addSubview:unavailableLabel];

    CGFloat installW = 100;
    installButton = [[NSButton alloc] initWithFrame:
        NSMakeRect(floor((BTPaneWidth - installW) / 2), messageY - METRICS_SPACE_12 - buttonH, installW, buttonH)];
    [installButton setTitle:@"Install..."];
    [installButton setBezelStyle:NSRoundedBezelStyle];
    [installButton setTarget:self];
    [installButton setAction:@selector(installTools:)];
    [installButton setHidden:YES];
    [installButton setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin];
    [mainView addSubview:installButton];

    /* The two switches share one group box at the top. */
    const CGFloat boxPad = METRICS_SPACE_16;
    const CGFloat settingsH = BTBoxTitleInset + boxPad + checkH
        + METRICS_RADIO_BUTTON_LINE_SPACING + boxPad;
    CGFloat settingsY = BTPaneHeight - METRICS_CONTENT_TOP_MARGIN - settingsH;
    NSBox *settingsBox = [self groupBoxWithTitle:@"Settings"
                                           frame:NSMakeRect(side, settingsY, contentW, settingsH)];
    [settingsBox setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [controlsView addSubview:settingsBox];

    CGFloat y = settingsH - BTBoxTitleInset - boxPad - checkH;
    powerCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(boxPad, y, contentW - 2 * boxPad, checkH)];
    [powerCheckbox setButtonType:NSSwitchButton];
    [powerCheckbox setTitle:@"Bluetooth On"];
    [powerCheckbox setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [powerCheckbox setTarget:self];
    [powerCheckbox setAction:@selector(settingChanged:)];
    [powerCheckbox setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [settingsBox addSubview:powerCheckbox];
    y -= METRICS_RADIO_BUTTON_LINE_SPACING;

    discoverableCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(boxPad, y, contentW - 2 * boxPad, checkH)];
    [discoverableCheckbox setButtonType:NSSwitchButton];
    [discoverableCheckbox setTitle:@"Discoverable"];
    [discoverableCheckbox setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [discoverableCheckbox setTarget:self];
    [discoverableCheckbox setAction:@selector(settingChanged:)];
    [discoverableCheckbox setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [settingsBox addSubview:discoverableCheckbox];

    /* Bottom-anchored: the status line. */
    statusLabel = [[NSTextField alloc] initWithFrame:
        NSMakeRect(side, METRICS_CONTENT_BOTTOM_MARGIN, contentW, BTStatusHeight)];
    [statusLabel setBezeled:NO];
    [statusLabel setEditable:NO];
    [statusLabel setSelectable:NO];
    [statusLabel setDrawsBackground:NO];
    [statusLabel setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [statusLabel setTextColor:[NSColor grayColor]];
    [statusLabel setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [controlsView addSubview:statusLabel];

    /* The devices box takes all the height the switches and the status
       line leave, so a taller host shows more of the list. */
    CGFloat devicesY = METRICS_CONTENT_BOTTOM_MARGIN + BTStatusHeight + METRICS_SPACE_8;
    CGFloat devicesH = settingsY - METRICS_SPACE_12 - devicesY;
    NSBox *devicesBox = [self groupBoxWithTitle:@"Devices"
                                          frame:NSMakeRect(side, devicesY, contentW, devicesH)];
    [devicesBox setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [controlsView addSubview:devicesBox];
    const CGFloat innerH = devicesH - BTBoxTitleInset;

    /* Bottom-anchored inside the box: the list's buttons. */
    CGFloat by = boxPad;
    scanButton = [[NSButton alloc] initWithFrame:NSMakeRect(boxPad, by, BTListButtonWidth, buttonH)];
    [scanButton setTitle:@"Scan"];
    [scanButton setTarget:self];
    [scanButton setAction:@selector(startScan:)];
    [scanButton setAutoresizingMask:NSViewMaxYMargin];
    [devicesBox addSubview:scanButton];

    CGFloat spinnerX = boxPad + BTListButtonWidth + METRICS_SPACE_8;
    scanSpinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(spinnerX, by + 2, 16, 16)];
    [scanSpinner setStyle:NSProgressIndicatorSpinningStyle];
    [scanSpinner setDisplayedWhenStopped:NO];
    [scanSpinner setControlSize:NSSmallControlSize];
    [scanSpinner setAutoresizingMask:NSViewMaxYMargin];
    [devicesBox addSubview:scanSpinner];

    removeButton = [[NSButton alloc] initWithFrame:
        NSMakeRect(spinnerX + 16 + METRICS_SPACE_8, by, BTListButtonWidth, buttonH)];
    [removeButton setTitle:@"Remove"];
    [removeButton setTarget:self];
    [removeButton setAction:@selector(removeDevice:)];
    [removeButton setEnabled:NO];
    [removeButton setAutoresizingMask:NSViewMaxYMargin];
    [devicesBox addSubview:removeButton];

    /* The list grows in both directions; the details keep their width. */
    CGFloat listTop = innerH - boxPad;
    CGFloat listBottom = by + buttonH + METRICS_SPACE_8;
    CGFloat listW = contentW - 2 * boxPad - BTDetailWidth - METRICS_SPACE_16;
    CGFloat listH = listTop - listBottom;

    devicesScrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(boxPad, listBottom, listW, listH)];
    [devicesScrollView setBorderType:NSBezelBorder];
    [devicesScrollView setHasVerticalScroller:YES];
    [devicesScrollView setAutohidesScrollers:YES];
    [devicesScrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    NSSize listContent = [devicesScrollView contentSize];
    devicesTable = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, listContent.width, listContent.height)];
    [devicesTable setRowHeight:METRICS_TEXT_INPUT_FIELD_HEIGHT];
    [devicesTable setAllowsEmptySelection:YES];
    [devicesTable setAllowsMultipleSelection:NO];
    [devicesTable setDataSource:self];
    [devicesTable setDelegate:self];
    [devicesTable setHeaderView:nil];
    [devicesTable setColumnAutoresizingStyle:NSTableViewUniformColumnAutoresizingStyle];

    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"device"];
    [col setWidth:listContent.width];
    [col setResizingMask:NSTableColumnAutoresizingMask];
    [col setEditable:NO];
    [devicesTable addTableColumn:col];
    [col release];

    [devicesScrollView setDocumentView:devicesTable];
    [devicesBox addSubview:devicesScrollView];

    /* The details, top-anchored at the right edge. */
    const NSUInteger detailMask = NSViewMinXMargin | NSViewMinYMargin;
    CGFloat detailX = boxPad + listW + METRICS_SPACE_16;
    CGFloat dy = listTop - checkH;

    deviceInfoLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(detailX, dy, BTDetailWidth, checkH)];
    [deviceInfoLabel setBezeled:NO];
    [deviceInfoLabel setEditable:NO];
    [deviceInfoLabel setSelectable:NO];
    [deviceInfoLabel setDrawsBackground:NO];
    [deviceInfoLabel setFont:METRICS_FONT_SYSTEM_BOLD_13];
    [deviceInfoLabel setStringValue:@"No device selected"];
    [deviceInfoLabel setAutoresizingMask:detailMask];
    [devicesBox addSubview:deviceInfoLabel];
    dy -= METRICS_SPACE_8 + BTDetailRowHeight;

    NSArray *keys = [NSArray arrayWithObjects:@"Type:", @"Address:", @"Paired:", @"Connected:",
                     [[backend trustSettingName] stringByAppendingString:@":"], @"Battery:", nil];
    NSTextField **vals[] = {&detailType, &detailAddress, &detailPaired, &detailConnected, &detailTrusted,
                            &detailBattery};
    NSUInteger fieldCount = sizeof(vals) / sizeof(vals[0]);
    CGFloat valueX = detailX + BTDetailKeyWidth + 4;

    for (NSUInteger i = 0; i < fieldCount; i++) {
        NSTextField *kl = [[NSTextField alloc] initWithFrame:
            NSMakeRect(detailX, dy, BTDetailKeyWidth, BTDetailRowHeight - 2)];
        [kl setBezeled:NO];
        [kl setEditable:NO];
        [kl setSelectable:NO];
        [kl setDrawsBackground:NO];
        [kl setStringValue:[keys objectAtIndex:i]];
        [kl setFont:METRICS_FONT_SYSTEM_REGULAR_11];
        [kl setTextColor:[NSColor grayColor]];
        [kl setAlignment:NSRightTextAlignment];
        [kl setAutoresizingMask:detailMask];
        [devicesBox addSubview:kl];
        [kl release];

        NSTextField *vl = [[NSTextField alloc] initWithFrame:
            NSMakeRect(valueX, dy, detailX + BTDetailWidth - valueX, BTDetailRowHeight - 2)];
        [vl setBezeled:NO];
        [vl setEditable:NO];
        [vl setSelectable:NO];
        [vl setDrawsBackground:NO];
        [vl setStringValue:@"-"];
        [vl setFont:METRICS_FONT_SYSTEM_REGULAR_11];
        [vl setAutoresizingMask:detailMask];
        [devicesBox addSubview:vl];
        *vals[i] = vl;
        dy -= BTDetailRowHeight;
    }

    dy -= METRICS_SPACE_8 + buttonH - BTDetailRowHeight;

    /* Pair shows only for a device from the scan, Connect and Disconnect
       only for a paired one, so they share one place, as wide as the
       column so that every title fits. */
    pairButton = [[NSButton alloc] initWithFrame:NSMakeRect(detailX, dy, BTDetailWidth, buttonH)];
    [pairButton setTitle:@"Pair"];
    [pairButton setTarget:self];
    [pairButton setAction:@selector(pairDevice:)];
    [pairButton setEnabled:NO];
    [pairButton setAutoresizingMask:detailMask];
    [devicesBox addSubview:pairButton];

    connectButton = [[NSButton alloc] initWithFrame:NSMakeRect(detailX, dy, BTDetailWidth, buttonH)];
    [connectButton setTitle:@"Connect"];
    [connectButton setTarget:self];
    [connectButton setAction:@selector(connectDevice:)];
    [connectButton setEnabled:NO];
    [connectButton setAutoresizingMask:detailMask];
    [devicesBox addSubview:connectButton];

    disconnectButton = [[NSButton alloc] initWithFrame:NSMakeRect(detailX, dy, BTDetailWidth, buttonH)];
    [disconnectButton setTitle:@"Disconnect"];
    [disconnectButton setTarget:self];
    [disconnectButton setAction:@selector(disconnectDevice:)];
    [disconnectButton setEnabled:NO];
    [disconnectButton setHidden:YES];
    [disconnectButton setAutoresizingMask:detailMask];
    [devicesBox addSubview:disconnectButton];
    dy -= buttonH + METRICS_SPACE_8;

    trustButton = [[NSButton alloc] initWithFrame:NSMakeRect(detailX, dy, BTDetailWidth, buttonH)];
    [trustButton setTitle:[backend trustActionTitleForTrusted:NO]];
    [trustButton setTarget:self];
    [trustButton setAction:@selector(trustDevice:)];
    [trustButton setEnabled:NO];
    [trustButton setAutoresizingMask:detailMask];
    [devicesBox addSubview:trustButton];

    return mainView;
}

- (void)setAdapterAvailable:(BOOL)available reason:(NSString *)reason
{
    BOOL toolMissing = !available && ![backend toolsInstalled];
    [controlsView setHidden:!available];
    [unavailableLabel setHidden:available];
    [installButton setHidden:!toolMissing || ![backend toolsInstallable]
                             || NSClassFromString(@"OnDemand") == Nil];
    if (!available) {
        if (toolMissing) {
            [unavailableLabel setStringValue:@"The Bluetooth tools are not installed."];
        } else if (reason != nil) {
            [unavailableLabel setStringValue:reason];
        } else {
            [unavailableLabel setStringValue:
                @"No Bluetooth adapter was found.\nMake sure it is connected and turned on."];
        }
    }
}

- (void)installTools:(id)sender
{
    (void)sender;
    NSString *path = [[NSBundle bundleForClass:[self class]] pathForResource:@"Dependencies" ofType:@"plist"];
    Class<BluetoothOnDemand> onDemand = (Class<BluetoothOnDemand>)NSClassFromString(@"OnDemand");
    if (path != nil && onDemand != Nil
        && [onDemand installPackagesFromPlistAtPath:path title:@"Bluetooth"]) {
        [self refreshFromSystem];
    }
}

#pragma mark - Refresh

- (void)refreshFromSystem
{
    [self queryBackendForgettingScan:YES];
}

- (void)pollDevices
{
    if (self.currentOperation != BTOperationIdle) {
        return;
    }
    [self queryBackendForgettingScan:NO];
}

/* One query at a time: a slow stack (BlueZ runs a tool per device) must
   not pile up polls behind each other. */
- (void)queryBackendForgettingScan:(BOOL)forgetScan
{
    if (queryInFlight) {
        return;
    }
    queryInFlight = YES;
    id<BluetoothBackend> be = backend;
    dispatch_async(backendQueue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BluetoothAdapterState *state = [[be adapterState] retain];
        NSArray *devices = [([state powered] ? [be knownDevices] : [NSArray array]) retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            queryInFlight = NO;
            [self applyAdapterState:state devices:devices forgetScan:forgetScan];
            [state release];
            [devices release];
        });
        [pool release];
    });
}

- (void)applyAdapterState:(BluetoothAdapterState *)state
                  devices:(NSArray *)devices
               forgetScan:(BOOL)forgetScan
{
    if (state == nil || [state unavailableReason] != nil) {
        [self setAdapterAvailable:NO reason:[state unavailableReason]];
        return;
    }
    [self setAdapterAvailable:YES reason:nil];
    /* An operation started while the query ran owns the switches until it
       ends and queries again itself. */
    if (self.currentOperation != BTOperationIdle && self.currentOperation != BTOperationScanning) {
        return;
    }

    [powerCheckbox setState:[state powered] ? NSOnState : NSOffState];
    [discoverableCheckbox setState:[state discoverable] ? NSOnState : NSOffState];

    NSString *selectedAddress = [[[[self selectedDevice] address] retain] autorelease];

    NSMutableArray *paired = [NSMutableArray array];
    NSMutableSet *pairedAddresses = [NSMutableSet set];
    for (BluetoothDevice *d in devices) {
        if ([d paired]) {
            [paired addObject:d];
            [pairedAddresses addObject:[d address]];
        }
    }
    NSMutableArray *discovered = [NSMutableArray array];
    if (!forgetScan && [state powered]) {
        for (BluetoothDevice *d in discoveredDevices) {
            if (![pairedAddresses containsObject:[d address]]) {
                [discovered addObject:d];
            }
        }
    }
    [pairedDevices release];
    pairedDevices = [paired copy];
    [discoveredDevices release];
    discoveredDevices = [discovered copy];

    [devicesTable reloadData];
    /* Keep the user's selection across polls by address: the rows can move
       as devices pair or vanish. */
    NSInteger row = -1;
    NSUInteger total = [pairedDevices count] + [discoveredDevices count];
    for (NSUInteger i = 0; selectedAddress != nil && i < total; i++) {
        BluetoothDevice *d = i < [pairedDevices count]
            ? [pairedDevices objectAtIndex:i]
            : [discoveredDevices objectAtIndex:i - [pairedDevices count]];
        if ([[d address] isEqualToString:selectedAddress]) {
            row = (NSInteger)i;
            break;
        }
    }
    if (row >= 0) {
        [devicesTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
                  byExtendingSelection:NO];
    } else {
        [devicesTable deselectAll:nil];
    }
    [self updateDetailForDevice:[self selectedDevice]];
    [self updateButtonStates];

    if (self.currentOperation == BTOperationIdle) {
        if ([state note] != nil) {
            [self updateStatus:[state note]];
        } else if (![state powered]) {
            [self updateStatus:@"Bluetooth off"];
        } else if ([[statusLabel stringValue] length] == 0
                   || [[statusLabel stringValue] isEqualToString:@"Bluetooth off"]) {
            [self updateStatus:@"Ready"];
        }
    }
}

#pragma mark - Detail & Button State

- (void)updateDetailForDevice:(BluetoothDevice *)dev
{
    if (!dev) {
        [deviceInfoLabel setStringValue:@"No device selected"];
        [detailType setStringValue:@"-"];
        [detailAddress setStringValue:@"-"];
        [detailPaired setStringValue:@"-"];
        [detailConnected setStringValue:@"-"];
        [detailTrusted setStringValue:@"-"];
        [detailBattery setStringValue:@"-"];
        [detailAddress setToolTip:nil];
        return;
    }
    [deviceInfoLabel setStringValue:[dev displayName]];
    [detailType setStringValue:[dev kind] ?: @"-"];
    [detailAddress setStringValue:[dev address]];
    /* An LE random address with its suffix can be wider than the field. */
    [detailAddress setToolTip:[dev address]];
    [detailPaired setStringValue:[dev paired] ? @"yes" : @"no"];
    if ([dev paired]) {
        [detailConnected setStringValue:[dev connected] ? @"yes" : @"no"];
        [detailTrusted setStringValue:[dev trusted] ? @"yes" : @"no"];
    } else {
        [detailConnected setStringValue:@"-"];
        [detailTrusted setStringValue:@"-"];
    }
    if ([dev batteryPercent] >= 0) {
        [detailBattery setStringValue:[NSString stringWithFormat:@"%ld%%", (long)[dev batteryPercent]]];
    } else {
        [detailBattery setStringValue:@"-"];
    }
}

- (void)updateButtonStates
{
    BluetoothDevice *dev = [self selectedDevice];
    BOOL idle = (self.currentOperation == BTOperationIdle);
    BOOL powered = ([powerCheckbox state] == NSOnState);
    BOOL discovered = [self isDiscoveredRow:[devicesTable selectedRow]];

    [powerCheckbox setEnabled:idle];
    [discoverableCheckbox setEnabled:powered && idle];
    [devicesTable setEnabled:powered];
    [scanButton setEnabled:powered && idle];

    /* A device from the scan can only be paired; a paired one has the
       other actions. */
    [pairButton setHidden:!discovered];
    [disconnectButton setHidden:discovered || ![dev connected]];
    [connectButton setHidden:discovered || [dev connected]];
    [trustButton setHidden:discovered];

    BOOL usable = powered && idle && dev != nil;
    [pairButton setEnabled:usable && discovered];
    [removeButton setEnabled:usable];
    [connectButton setEnabled:usable && !discovered && ![dev connected]];
    [disconnectButton setEnabled:usable && !discovered && [dev connected]];
    [trustButton setEnabled:usable && !discovered];
    [trustButton setTitle:[backend trustActionTitleForTrusted:[dev trusted]]];
}

- (BOOL)isDiscoveredRow:(NSInteger)row
{
    return row >= 0 && (NSUInteger)row >= [pairedDevices count]
        && (NSUInteger)row < [pairedDevices count] + [discoveredDevices count];
}

- (BluetoothDevice *)selectedDevice
{
    NSInteger row = [devicesTable selectedRow];
    if (row < 0) {
        return nil;
    }
    NSUInteger urow = (NSUInteger)row;
    if (urow < [pairedDevices count]) {
        return [pairedDevices objectAtIndex:urow];
    }
    urow -= [pairedDevices count];
    if (urow < [discoveredDevices count]) {
        return [discoveredDevices objectAtIndex:urow];
    }
    return nil;
}

#pragma mark - Operations

- (BOOL)beginOperation:(BTOperation)op status:(NSString *)status
{
    if (self.currentOperation != BTOperationIdle) {
        [self updateStatus:@"Please wait for the current operation to complete"];
        return NO;
    }
    self.currentOperation = op;
    [self updateStatus:status ?: @"Working..."];
    [self updateButtonStates];
    return YES;
}

/* Ends the operation and reads the new state, which the operation changed. */
- (void)endOperationWithStatus:(NSString *)status
{
    NSDebugLLog(@"gwcomp", @"Bluetooth: operation ended: %@", status);
    self.currentOperation = BTOperationIdle;
    [self updateStatus:status ?: @"Ready"];
    [self updateButtonStates];
    [self queryBackendForgettingScan:NO];
}

/* Runs one backend call off the main thread, then hands its message (nil
   on success) back to the main thread. */
- (void)runDeviceOperation:(BTOperation)op
                    status:(NSString *)status
                      call:(NSString *(^)(id<BluetoothBackend> be))call
                      done:(NSString *)doneStatus
{
    if (![self beginOperation:op status:status]) {
        return;
    }
    id<BluetoothBackend> be = backend;
    dispatch_async(backendQueue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSString *error = [call(be) copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error != nil) {
                NSLog(@"Bluetooth: %@", error);
            }
            [self endOperationWithStatus:error ?: doneStatus];
            [error release];
        });
        [pool release];
    });
}

#pragma mark - Power / Discoverable

- (IBAction)settingChanged:(id)sender
{
    BOOL powerOn = ([powerCheckbox state] == NSOnState);
    BOOL discOn = ([discoverableCheckbox state] == NSOnState);
    BOOL powerChanged = (sender == powerCheckbox);
    NSString *status = powerChanged ? (powerOn ? @"Turning Bluetooth on..." : @"Turning Bluetooth off...")
                                    : (discOn ? @"Making this computer discoverable..." : @"Hiding this computer...");
    if (![self beginOperation:BTOperationSwitching status:status]) {
        /* The click already flipped the box; undo it, the state did not
           change. */
        [sender setState:[sender state] == NSOnState ? NSOffState : NSOnState];
        return;
    }
    id<BluetoothBackend> be = backend;
    dispatch_async(backendQueue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BOOL ok = powerChanged ? [be setPowered:powerOn] : [be setDiscoverable:discOn];
        /* A controller takes a moment to power up or down; wait for it to
           report the new state rather than show the old one again. */
        for (int i = 0; ok && powerChanged && i < 10; i++) {
            if ([[be adapterState] powered] == powerOn) {
                break;
            }
            [NSThread sleepForTimeInterval:0.5];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self endOperationWithStatus:ok ? nil : @"Bluetooth did not accept the change"];
        });
        [pool release];
    });
}

#pragma mark - Pairing

- (IBAction)pairDevice:(id)sender
{
    (void)sender;
    BluetoothDevice *dev = [[[self selectedDevice] retain] autorelease];
    if (!dev) {
        return;
    }
    NSLog(@"Bluetooth: pairing with %@ (%@)", [dev displayName], [dev address]);
    if (![self beginOperation:BTOperationPairing
                       status:[NSString stringWithFormat:@"Pairing with %@...", [dev displayName]]]) {
        return;
    }
    id<BluetoothBackend> be = backend;
    NSString *address = [dev address];
    dispatch_async(backendQueue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BluetoothPairingStep *step = [[be pairDevice:address] retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self handlePairingStep:step device:dev];
            [step release];
        });
        [pool release];
    });
}

- (void)handlePairingStep:(BluetoothPairingStep *)step device:(BluetoothDevice *)dev
{
    NSString *reply = nil;
    BOOL cancelled = NO;
    switch ([step state]) {
    case BluetoothPairingSucceeded:
        NSLog(@"Bluetooth: paired with %@ (%@)", [dev displayName], [dev address]);
        [self endOperationWithStatus:[NSString stringWithFormat:@"Paired with %@", [dev displayName]]];
        return;
    case BluetoothPairingFailed:
        NSLog(@"Bluetooth: pairing with %@ failed: %@", [dev address], [step message]);
        [self endOperationWithStatus:[step message] ?: @"Pairing failed"];
        return;
    case BluetoothPairingNeedsAnswer:
        /* No answer is a refusal, which the device is told rather than
           left waiting. */
        reply = [self askForPairingReply:step device:dev];
        cancelled = (reply == nil);
        [self updateStatus:[NSString stringWithFormat:@"Pairing with %@...", [dev displayName]]];
        break;
    case BluetoothPairingWaitingForDevice:
        [self updateStatus:[NSString stringWithFormat:@"Type %@ on %@, then press Enter on it",
                            [step passkey], [dev displayName]]];
        break;
    }
    id<BluetoothBackend> be = backend;
    NSString *address = [dev address];
    dispatch_async(backendQueue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BluetoothPairingStep *next = cancelled
            ? [[be cancelPairingWithDevice:address step:step] retain]
            : [[be continuePairingWithDevice:address step:step reply:reply] retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self handlePairingStep:next device:dev];
            [next release];
        });
        [pool release];
    });
}

/* nil when the user cancels. */
- (NSString *)askForPairingReply:(BluetoothPairingStep *)step device:(BluetoothDevice *)dev
{
    NSString *title = [NSString stringWithFormat:@"Pair with %@", [dev displayName]];
    switch ([step method]) {
    case BluetoothPairingMethodNumericComparison: {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:title];
        [alert setInformativeText:[NSString stringWithFormat:
            @"Does %@ show the number %@?", [dev displayName], [step passkey]]];
        [alert addButtonWithTitle:@"Pair"];
        [alert addButtonWithTitle:@"Cancel"];
        return [alert runModal] == NSAlertFirstButtonReturn ? @"yes" : nil;
    }
    case BluetoothPairingMethodAuthorization: {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:title];
        [alert setInformativeText:[step service] != nil
            ? [NSString stringWithFormat:@"Allow %@ to use the service %@?", [dev displayName], [step service]]
            : [NSString stringWithFormat:@"Allow %@ to pair with this computer?", [dev displayName]]];
        [alert addButtonWithTitle:@"Allow"];
        [alert addButtonWithTitle:@"Cancel"];
        return [alert runModal] == NSAlertFirstButtonReturn ? @"yes" : nil;
    }
    case BluetoothPairingMethodPasskeyEntry:
        return [self promptForText:[NSString stringWithFormat:@"Enter the passkey %@ shows:", [dev displayName]]
                             title:title
                       placeholder:@"Passkey"];
    default:
        return [self promptForText:[NSString stringWithFormat:@"Enter the PIN for %@:", [dev displayName]]
                             title:title
                       placeholder:@"PIN code"];
    }
}

/* As an action, -stopModalWithCode: would get the button for its code. */
- (void)endPrompt:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}

- (NSString *)promptForText:(NSString *)message title:(NSString *)title placeholder:(NSString *)placeholder
{
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 320, 140)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [panel setTitle:title];
    [panel center];

    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 95, 280, 20)];
    [label setBezeled:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setDrawsBackground:NO];
    [label setStringValue:message];
    [label setFont:[NSFont systemFontOfSize:12]];
    [[panel contentView] addSubview:label];
    [label release];

    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 55, 280, 24)];
    [input setPlaceholderString:placeholder];
    [[panel contentView] addSubview:input];

    NSButton *okButton = [[NSButton alloc] initWithFrame:NSMakeRect(130, 10, 80, 28)];
    [okButton setTitle:@"Pair"];
    [okButton setBezelStyle:NSRoundedBezelStyle];
    [okButton setKeyEquivalent:@"\r"];
    [okButton setTarget:self];
    [okButton setAction:@selector(endPrompt:)];
    [okButton setTag:NSModalResponseOK];
    [[panel contentView] addSubview:okButton];

    NSButton *cancelButton = [[NSButton alloc] initWithFrame:NSMakeRect(215, 10, 80, 28)];
    [cancelButton setTitle:@"Cancel"];
    [cancelButton setBezelStyle:NSRoundedBezelStyle];
    [cancelButton setKeyEquivalent:@"\033"];
    [cancelButton setTarget:self];
    [cancelButton setAction:@selector(endPrompt:)];
    [cancelButton setTag:NSModalResponseCancel];
    [[panel contentView] addSubview:cancelButton];

    [panel setInitialFirstResponder:input];
    NSInteger code = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];

    NSString *result = nil;
    if (code == NSModalResponseOK) {
        result = [[[input stringValue] copy] autorelease];
    }
    [input release];
    [okButton release];
    [cancelButton release];
    [panel release];
    return [result length] > 0 ? result : nil;
}

#pragma mark - Device Actions

- (IBAction)connectDevice:(id)sender
{
    (void)sender;
    BluetoothDevice *dev = [self selectedDevice];
    if (!dev) {
        return;
    }
    NSString *address = [dev address];
    [self runDeviceOperation:BTOperationConnecting
                      status:[NSString stringWithFormat:@"Connecting to %@...", [dev displayName]]
                        call:^NSString *(id<BluetoothBackend> be) { return [be connectDevice:address]; }
                        done:@"Connected"];
}

- (IBAction)disconnectDevice:(id)sender
{
    (void)sender;
    BluetoothDevice *dev = [self selectedDevice];
    if (!dev) {
        return;
    }
    NSString *address = [dev address];
    [self runDeviceOperation:BTOperationDisconnecting
                      status:[NSString stringWithFormat:@"Disconnecting %@...", [dev displayName]]
                        call:^NSString *(id<BluetoothBackend> be) { return [be disconnectDevice:address]; }
                        done:@"Disconnected"];
}

- (IBAction)trustDevice:(id)sender
{
    (void)sender;
    BluetoothDevice *dev = [self selectedDevice];
    if (!dev) {
        return;
    }
    NSString *address = [dev address];
    BOOL trust = ![dev trusted];
    [self runDeviceOperation:BTOperationChangingDevice
                      status:@"Changing the device's setting..."
                        call:^NSString *(id<BluetoothBackend> be) { return [be setDevice:address trusted:trust]; }
                        done:@"Ready"];
}

- (IBAction)removeDevice:(id)sender
{
    (void)sender;
    BluetoothDevice *dev = [self selectedDevice];
    if (!dev) {
        return;
    }
    NSString *address = [dev address];
    [self runDeviceOperation:BTOperationChangingDevice
                      status:[NSString stringWithFormat:@"Removing %@...", [dev displayName]]
                        call:^NSString *(id<BluetoothBackend> be) { return [be removeDevice:address]; }
                        done:@"Removed"];
}

- (IBAction)startScan:(id)sender
{
    (void)sender;
    if (![self beginOperation:BTOperationScanning
                       status:[NSString stringWithFormat:@"Scanning for %.0f seconds...", BTScanSeconds]]) {
        return;
    }
    [scanSpinner startAnimation:nil];
    id<BluetoothBackend> be = backend;
    dispatch_async(backendQueue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSArray *found = [[be scanForDevices:BTScanSeconds] retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            [scanSpinner stopAnimation:nil];
            NSMutableSet *pairedAddresses = [NSMutableSet set];
            for (BluetoothDevice *d in pairedDevices) {
                [pairedAddresses addObject:[d address]];
            }
            NSMutableArray *fresh = [NSMutableArray array];
            for (BluetoothDevice *d in found) {
                if (![d paired] && ![pairedAddresses containsObject:[d address]]) {
                    [fresh addObject:d];
                }
            }
            NSLog(@"Bluetooth: scan found %lu new device(s), %lu in all",
                  (unsigned long)[fresh count], (unsigned long)[found count]);
            [discoveredDevices release];
            discoveredDevices = [fresh copy];
            [devicesTable reloadData];
            [found release];
            [self endOperationWithStatus:[fresh count] > 0 ? @"Scan complete" : @"No new devices found"];
        });
        [pool release];
    });
}

#pragma mark - NSTableView

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return (NSInteger)([pairedDevices count] + [discoveredDevices count]);
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
    (void)tableView;
    (void)tableColumn;
    if (row < 0) {
        return @"";
    }
    NSUInteger urow = (NSUInteger)row;
    BOOL discovered = (urow >= [pairedDevices count]);
    if (discovered) {
        urow -= [pairedDevices count];
        if (urow >= [discoveredDevices count]) {
            return @"";
        }
    }
    BluetoothDevice *d = discovered ? [discoveredDevices objectAtIndex:urow] : [pairedDevices objectAtIndex:urow];
    NSString *kind = [d kind] ? [[d kind] stringByAppendingString:@" "] : @"";
    /* A paired device shows whether it is connected, a found one that it
       can be added. */
    NSString *mark = discovered ? @"+" : ([d connected] ? @"●" : @"○");
    return [NSString stringWithFormat:@"%@%@ %@", kind, mark, [d listTitle]];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    (void)notification;
    [self updateDetailForDevice:[self selectedDevice]];
    [self updateButtonStates];
}

#pragma mark - Helpers

- (void)updateStatus:(NSString *)message
{
    [statusLabel setStringValue:(message ? message : @"")];
}

@end
