/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The wireless network: its signal on the bar, and a menu to join a
 * network (asking for its password with the wlanauth helper), leave it,
 * turn the radio off and on, and create a network of this computer's own.
 * It asks the network backends of libNetworkBackend, as the Network pane
 * does.  Every backend call runs processes (nmcli, ifconfig) that take as
 * long as they like, so all of them run on one queue of the item's own,
 * never on the thread that draws the bar; the results come back to the
 * main thread, which owns the state. */

#import <AppKit/AppKit.h>
#import "StatusBar.h"
#import "StatusItemRefresh.h"
#import "NetworkBackend.h"
#import "NMBackend.h"
#import "BSDBackend.h"
#import "NextBSDNetworkBackend.h"
#import "CaptivePortalDetector.h"
#import "NetworkAccessPointPanel.h"
#import "NetworkAccessPointSettings.h"
#import "WLANMenuListPolicy.h"
#include <string.h>
#include <sys/utsname.h>
#if defined(__FreeBSD__) || defined(__DragonFly__)
#include <sys/sysctl.h>
#endif

/* A refresh costs one or two nmcli calls; opening the menu refreshes at
   once (ARCHITECTURE "Timers": Status item refresh). */
static const NSTimeInterval RefreshInterval = 10.0;
static const NSUInteger NetworksInMenu = 20;

/* Whether the computer has a wireless device.  Only Linux can say so
   cheaply (every cfg80211 radio is listed in /sys/class/ieee80211); the
   other systems answer YES and keep asking. */
static BOOL HasWLANDevice(void)
{
#if defined(__linux__)
    NSFileManager *files = [NSFileManager defaultManager];
    return ![files fileExistsAtPath:@"/sys/class/net"]
        || [[files contentsOfDirectoryAtPath:@"/sys/class/ieee80211" error:NULL] count] > 0;
#else
    return YES;
#endif
}

static BOOL UsesBSDBackend(void)
{
#if defined(__OpenBSD__) || defined(__NetBSD__)
    return YES;
#elif defined(__FreeBSD__) || defined(__DragonFly__)
    char type[64] = {0};
    size_t length = sizeof(type) - 1;
    struct utsname names;
    return (sysctlbyname("kern.ostype", type, &length, NULL, 0) == 0
            && (strcmp(type, "FreeBSD") == 0 || strcmp(type, "DragonFly") == 0))
        || [[NSFileManager defaultManager] isExecutableFileAtPath:@"/usr/sbin/sysrc"]
        || (uname(&names) == 0
            && (strcmp(names.sysname, "FreeBSD") == 0 || strcmp(names.sysname, "DragonFly") == 0));
#else
    return NO;
#endif
}

/* NextBSD before the BSD check, which it passes: there wland and
   ipconfigd own the network. */
static id<NetworkBackend> CreateBackend(void)
{
    if ([NextBSDNetworkBackend isSupportedSystem]) {
        return [[NextBSDNetworkBackend alloc] init];
    }
    if (UsesBSDBackend()) {
        return [[BSDBackend alloc] init];
    }
    return [[NMBackend alloc] init];
}

static NSString *Run(NSString *tool, NSArray *arguments, int *status)
{
    NSTask *task = [[NSTask alloc] init];
    NSPipe *output = [NSPipe pipe];
    [task setLaunchPath:tool];
    [task setArguments:arguments];
    [task setStandardOutput:output];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        NSLog(@"WLAN: %@ did not start: %@", tool, exception);
        return nil;
    }
    /* Read before waiting: a child that fills the pipe never ends. */
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    *status = [task terminationStatus];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

/* NetworkManager's active wireless connection, asked directly: the scan
   and the backend's cache both miss an association that NetworkManager
   already has right after connecting or starting. */
static WLAN *ActiveWLANFromNMCLI(void)
{
    int status = 0;
    NSString *text = Run(@"/usr/bin/nmcli", @[ @"-t", @"-f", @"NAME,TYPE,DEVICE", @"connection",
                                               @"show", @"--active" ], &status);
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByString:@":"];
        if ([fields count] >= 2 && [fields[1] isEqualToString:@"802-11-wireless"]) {
            WLAN *live = [[WLAN alloc] init];
            [live setSsid:fields[0]];
            [live setIsConnected:YES];
            return live;
        }
    }
    return nil;
}

/* What one refresh found, handed from the item's queue to the main
   thread. */
@interface WLANReading : NSObject
@property (nonatomic) BOOL available, enabled, accessPointPossible;
@property (nonatomic, strong) NSArray *networks;
@property (nonatomic, strong) WLAN *connected;
@property (nonatomic, copy) NSString *accessPointSSID;
@end

@implementation WLANReading
@end

@interface WLANStatusItem : NSObject <NetworkBackendDelegate>
/* Set by the tests: the check goes to the Internet. */
@property (nonatomic) BOOL noInternetCheck;
@end

@implementation WLANStatusItem
{
    NSStatusItem *_item;
    id<NetworkBackend> _backend;
    dispatch_queue_t _queue;
    StatusItemRefresh *_refresh;
    /* Main thread. */
    BOOL _available, _enabled, _accessPointPossible, _internet, _busy, _menuWaiting;
    BOOL _again, _againForMenu;
    WLAN *_connected;
    NSArray *_networks;
    NSString *_accessPointSSID, *_checkedSSID, *_portalOpenedFor;
    /* The item's queue: the radio state last read, and whether there is
       one. */
    BOOL _radioKnown, _radioEnabled;
}

- (instancetype)init
{
    return [self initWithBackend:CreateBackend()];
}

/* The tests give a stand-in backend. */
- (instancetype)initWithBackend:(id<NetworkBackend>)backend
{
    self = [super init];
    if (self == nil || [NSStatusBar systemStatusBar] == nil || backend == nil) {
        return nil;
    }
    _backend = backend;
    [_backend setDelegate:self];
    _queue = dispatch_queue_create("io.github.gershwin-desktop.statusitem.wlan", NULL);
    _networks = @[];
    _item = StatusItemMake(self, @"WLAN");
    [_item setLength:NSVariableStatusItemLength];
    [[_item button] setToolTip:NSLocalizedString(@"WLAN", nil)];
    [self show];
    __weak WLANStatusItem *weakSelf = self;
    _refresh = [[StatusItemRefresh alloc] initWithItem:_item interval:RefreshInterval
                                                action:^{ [weakSelf refresh:NO]; }];
    return self;
}

- (void)dealloc
{
    [_refresh stop];
    [_backend setDelegate:nil];
}

#pragma mark - State

/* The menu and the bar share these levels, so a network looks the same
   in both. */
+ (NSString *)iconNameForSignal:(int)dBm
{
    return dBm >= -50 ? @"wlan" : dBm >= -60 ? @"wlan-good" : dBm >= -70 ? @"wlan-ok" : @"wlan-weak";
}

/* Radio on but not joined shows the grey arcs, never a level borrowed
   from another network; a strength of 0 is "not measured" (real ones are
   negative), shown as full arcs for "connected". */
- (NSString *)iconName
{
    if (!_available || (_enabled && _connected == nil)) {
        return @"wlan-disabled";
    }
    if (!_enabled) {
        return @"wlan-off";
    }
    int signal = [_connected signalStrength];
    return signal >= 0 ? @"wlan" : [WLANStatusItem iconNameForSignal:signal];
}

- (void)show
{
    NSImage *image = StatusItemImage([self class], [self iconName]);
    if ([[_item button] image] != image) {
        [[_item button] setImage:image];
    }
}

/* One refresh at a time.  One asked for while another runs follows it,
   once however many were asked: the state may have changed after the
   running read asked about it, and a menu wants what only its own read
   asks. */
- (void)refresh:(BOOL)forMenu
{
    if (_busy) {
        _again = YES;
        _againForMenu = _againForMenu || forMenu;
        return;
    }
    _busy = YES;
    _menuWaiting = forMenu;
    /* A network of this computer's own only starts from the menu or the
       Network pane, so a tick asks about it only while one runs. */
    BOOL askAccessPoint = forMenu || _accessPointSSID != nil;
    dispatch_async(_queue, ^{
        @autoreleasepool {
            WLANReading *reading = nil;
            @try {
                reading = [self readForMenu:forMenu accessPoint:askAccessPoint];
            } @catch (NSException *exception) {
                NSLog(@"WLAN: the refresh failed: %@", exception);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [self commit:reading];
            });
        }
    });
}

/* On the item's queue. */
- (WLANReading *)readForMenu:(BOOL)forMenu accessPoint:(BOOL)askAccessPoint
{
    WLANReading *reading = [[WLANReading alloc] init];
    reading.available = [_backend isAvailable];
    BOOL keepsList = [(id)_backend respondsToSelector:@selector(scanForWLANsRescanning:)];
    /* A tick reads NetworkManager's list first: networks in it mean the
       radio is on, so the radio state is asked only when it is empty. */
    NSArray *listed = reading.available && !askAccessPoint && keepsList
        ? [(NMBackend *)_backend scanForWLANsRescanning:NO] : nil;
    if (!reading.available) {
        return reading;
    }
    if ([listed count] > 0) {
        reading.enabled = YES;
    } else if (listed != nil && _radioKnown && !HasWLANDevice()) {
        /* Without a wireless device the radio only changes from the menu,
           which reads it again. */
        reading.enabled = _radioEnabled;
    } else {
        reading.enabled = _radioEnabled = [_backend isWLANEnabled];
        _radioKnown = YES;
    }
    if (!reading.enabled) {
        return reading;
    }
    reading.accessPointPossible = [(id)_backend respondsToSelector:@selector(canCreateAccessPoint)]
                                  && [_backend canCreateAccessPoint];
    if (reading.accessPointPossible && askAccessPoint) {
        reading.accessPointSSID = [_backend activeAccessPointSSID];
        if (reading.accessPointSSID != nil) {
            return reading;
        }
    }
    /* A tick reads only the list NetworkManager keeps: a scan of the air
       costs power and slows the link in use.  Opening the menu scans. */
    reading.networks = listed ?: (forMenu || !keepsList
        ? [_backend scanForWLANs] : [(NMBackend *)_backend scanForWLANsRescanning:NO]);
    /* The scan says which network is in use; the backend's own answer is
       the previous scan's. */
    for (WLAN *network in reading.networks) {
        if ([network isConnected]) {
            reading.connected = network;
            break;
        }
    }
    if (reading.connected == nil) {
        reading.connected = [_backend connectedWLAN];
    }
    if (reading.connected == nil && forMenu && [(id)_backend isKindOfClass:[NMBackend class]]) {
        reading.connected = ActiveWLANFromNMCLI();
    }
    return reading;
}

- (void)commit:(WLANReading *)reading
{
    BOOL forMenu = _menuWaiting;
    _busy = NO;
    _menuWaiting = NO;
    if (_again) {
        BOOL againForMenu = _againForMenu;
        _again = NO;
        _againForMenu = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refresh:againForMenu];
        });
    }
    if (reading == nil) {
        return;
    }
    _available = reading.available;
    _enabled = reading.enabled;
    _accessPointPossible = reading.accessPointPossible;
    _accessPointSSID = reading.accessPointSSID;
    if (!_available || !_enabled) {
        _networks = @[];
        _connected = nil;
    } else {
        /* An empty scan keeps the list (WLANMenuListPolicy); with no
           connection either it is a query that failed, not proof that the
           network went away. */
        _networks = [WLANMenuListPolicy networkListAfterScan:reading.networks cachedList:_networks
                                                  connected:reading.connected != nil];
        if ([reading.networks count] > 0 || reading.connected != nil) {
            _connected = reading.connected;
        }
    }
    [self show];
    [self checkInternet:forMenu];
}

/* Whether the joined network reaches the Internet.  Right after joining the
   network may not answer yet, so every refresh asks again (the detector
   limits its own rate) until the Internet is reached or the login page has
   been opened; opening the menu asks without that limit. */
- (void)checkInternet:(BOOL)forMenu
{
    NSString *ssid = [_connected ssid];
    if (ssid == nil) {
        /* Joining the same network again checks it anew. */
        _checkedSSID = nil;
        _portalOpenedFor = nil;
        return;
    }
    if (_noInternetCheck) {
        _checkedSSID = ssid;
        return;
    }
    if (![ssid isEqualToString:_checkedSSID]) {
        _checkedSSID = ssid;
        _portalOpenedFor = nil;
        _internet = NO;
    } else if (!forMenu && (_internet || [ssid isEqualToString:_portalOpenedFor])) {
        return;
    }
    __weak WLANStatusItem *weakSelf = self;
    void (^done)(BOOL, NSString *) = ^(BOOL captive, NSString *url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf portalOf:ssid captive:captive url:url];
        });
    };
    if (forMenu) {
        [CaptivePortalDetector checkForCaptivePortalForceWithCompletion:done];
    } else {
        [CaptivePortalDetector checkForCaptivePortalWithCompletion:done];
    }
}

/* A login page is opened in the browser once per network: a dialog would
   hold up the whole bar (a modal run blocks the toolkit's X events). */
- (void)portalOf:(NSString *)ssid captive:(BOOL)captive url:(NSString *)url
{
    if (![ssid isEqualToString:[_connected ssid]]) {
        return;
    }
    _internet = !captive;
    if (captive && [url length] > 0 && ![_portalOpenedFor isEqualToString:ssid]) {
        _portalOpenedFor = ssid;
        StatusItemOpenURL([NSURL URLWithString:url]);
    }
}

#pragma mark - Menu

- (NSMenuItem *)addTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action
{
    return StatusItemAddLine(menu, title, action, self);
}

- (void)menuWillOpen:(NSMenu *)menu
{
    [self refresh:YES];
}

/* The last known state only, no scan: the refresh the opening starts
   updates the icon when it lands and the list at the next opening. */
- (void)fillMenu:(NSMenu *)menu
{
    NSMenuItem *preferences = StatusItemPreferencesItem(@"Network",
        NSLocalizedString(@"Network", @"Menu extra: the name of the extra's pane"));
    if (!_available) {
        [self addTo:menu title:NSLocalizedString(@"WLAN: Unavailable", @"WLAN extra: no network backend")
             action:NULL];
        return;
    }
    if (!_enabled) {
        [self addTo:menu title:NSLocalizedString(@"WLAN: Off", @"WLAN extra: the radio is off") action:NULL];
        [menu addItem:[NSMenuItem separatorItem]];
        [self addTo:menu title:NSLocalizedString(@"Turn WLAN On", @"WLAN extra: switch the radio on")
             action:@selector(turnOn:)];
        return;
    }
    if (_accessPointSSID != nil) {
        /* The radio serves the network it created; nothing else can be
           joined until it stops. */
        NSString *password = [NetworkAccessPointSettings password];
        [self addTo:menu title:[NSString stringWithFormat:NSLocalizedString(@"Network: %@",
                                   @"WLAN extra: name of the created network"), _accessPointSSID]
             action:NULL];
        [self addTo:menu
              title:[password length] > 0
                  ? [NSString stringWithFormat:NSLocalizedString(@"Password: %@",
                        @"WLAN extra: password of the created network"), password]
                  : NSLocalizedString(@"Open: no password", @"WLAN extra: the created network has no password")
             action:NULL];
        [menu addItem:[NSMenuItem separatorItem]];
        [self addTo:menu title:NSLocalizedString(@"Stop Network", @"WLAN extra: stop the created network")
             action:@selector(stopNetwork:)];
        [menu addItem:[NSMenuItem separatorItem]];
        [menu addItem:preferences];
        return;
    }
    NSString *joined = [_connected ssid];
    if (joined != nil) {
        NSString *format = _internet
            ? NSLocalizedString(@"Connected: %@", @"WLAN extra: the joined network")
            : NSLocalizedString(@"Connected: %@ (No Internet)", @"WLAN extra: joined, but no Internet access");
        [self addTo:menu title:[NSString stringWithFormat:format, joined] action:NULL];
        [self addTo:menu title:[NSString stringWithFormat:NSLocalizedString(@"Signal: %d dBm",
                                   @"WLAN extra: signal strength"), [_connected signalStrength]]
             action:NULL];
        [menu addItem:[NSMenuItem separatorItem]];
        [self addTo:menu title:NSLocalizedString(@"Disconnect", @"WLAN extra: leave the network")
             action:@selector(disconnect:)];
    } else {
        [self addTo:menu title:NSLocalizedString(@"Not Connected", @"WLAN extra: no network joined")
             action:NULL];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    for (WLAN *network in [_networks count] > NetworksInMenu
             ? [_networks subarrayWithRange:NSMakeRange(0, NetworksInMenu)] : _networks) {
        if ([[network ssid] length] == 0) {
            continue;
        }
        NSString *icon = [WLANStatusItem iconNameForSignal:[network signalStrength]];
        if ([network security] != WLANSecurityNone) {
            icon = [icon stringByAppendingString:@"-locked"];
        }
        NSMenuItem *item = [self addTo:menu title:[network ssid] action:@selector(join:)];
        [item setImage:StatusItemImage([self class], icon)];
        [item setRepresentedObject:network];
        [item setState:[[network ssid] isEqualToString:joined] ? NSOnState : NSOffState];
    }
    if (_accessPointPossible) {
        [menu addItem:[NSMenuItem separatorItem]];
        [self addTo:menu title:NSLocalizedString(@"Create Network...", @"WLAN extra: start an access point")
             action:@selector(createNetwork:)];
    }
    /* Not offered where the system keeps the radio on (NextBSD's wland). */
    if (![(id)_backend respondsToSelector:@selector(canTurnWLANOff)] || [_backend canTurnWLANOff]) {
        [menu addItem:[NSMenuItem separatorItem]];
        [self addTo:menu title:NSLocalizedString(@"Turn WLAN Off", @"WLAN extra: switch the radio off")
             action:@selector(turnOff:)];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:preferences];
}

#pragma mark - Actions

/* A change on the item's queue, then a refresh that shows it. */
- (void)change:(void (^)(id<NetworkBackend> backend))work
{
    id<NetworkBackend> backend = _backend;
    dispatch_async(_queue, ^{
        @autoreleasepool {
            @try {
                work(backend);
            } @catch (NSException *exception) {
                NSLog(@"WLAN: the change failed: %@", exception);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [self refresh:NO];
            });
        }
    });
}

- (void)turnOn:(id)sender
{
    [self change:^(id<NetworkBackend> backend) {
        [backend setWLANEnabled:YES];
        self->_radioKnown = NO;
    }];
}

- (void)turnOff:(id)sender
{
    [self change:^(id<NetworkBackend> backend) {
        [backend setWLANEnabled:NO];
        self->_radioKnown = NO;
    }];
}

- (void)disconnect:(id)sender
{
    [self change:^(id<NetworkBackend> backend) {
        [backend disconnectFromWLAN];
    }];
}

/* wlanauth: at the top of this bundle, else in the program's resources
   (the old Menu keeps it there), else on the system.  Next to the
   bundle's executable the toolkit takes this bundle for the helper's
   main bundle, so the helper speaks the bundle's languages. */
- (NSString *)passwordHelper
{
    NSMutableArray *places = [NSMutableArray array];
    for (NSString *place in @[ [[NSBundle bundleForClass:[self class]] bundlePath] ?: @"",
                               [[NSBundle mainBundle] resourcePath] ?: @"" ]) {
        if ([place length] > 0) {
            [places addObject:place];
        }
    }
    [places addObjectsFromArray:@[ @"/usr/local/bin", @"/usr/bin", @"/bin" ]];
    for (NSString *place in places) {
        NSString *path = [place stringByAppendingPathComponent:@"wlanauth"];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

/* The password dialog waits for the person: on a queue of its own, so
   neither the bar nor the refreshes wait with it. */
- (void)join:(NSMenuItem *)sender
{
    WLAN *network = [sender representedObject];
    BOOL secured = [network security] != WLANSecurityNone;
    NSString *helper = secured ? [self passwordHelper] : nil;
    if (secured && helper == nil) {
        NSLog(@"WLAN: wlanauth is missing, no password can be asked for");
        NSBeep();
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSString *password = nil;
            if (secured) {
                int status = -1;
                password = [Run(helper, @[ [network ssid] ], &status) stringByTrimmingCharactersInSet:
                               [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (status != 0 || [password length] == 0) {
                    return;
                }
            }
            [self change:^(id<NetworkBackend> backend) {
                [backend connectToWLAN:network withPassword:password];
            }];
        }
    });
}

- (void)refreshLater:(NSTimeInterval)delay
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self refresh:NO];
    });
}

- (void)createNetwork:(id)sender
{
    /* The dialog after the menu has closed, not inside its tracking. */
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *leaving = [(id)self->_backend respondsToSelector:@selector(networkLeftByAccessPoint)]
            ? [self->_backend networkLeftByAccessPoint] : nil;
        if (![NetworkAccessPointPanel runWithLeavingNetwork:leaving]
            || ![NetworkAccessPointSettings installPackagesFromBundle:[NSBundle bundleForClass:[self class]]]) {
            return;
        }
        /* Starting only launches sudo and the helper, which report back
           through the delegate; the network is there a few seconds
           later (ARCHITECTURE "Timers": WLAN own network). */
        [self->_backend startAccessPointWithSSID:[NetworkAccessPointSettings name]
                                        password:[NetworkAccessPointSettings password]];
        [self refreshLater:5.0];
    });
}

- (void)stopNetwork:(id)sender
{
    [_backend stopAccessPoint];
    [self refreshLater:3.0];
}

/* What failed in the background (a network that could not be joined or
   created), after the call that reported it returned: the alert runs a
   modal loop of its own.  A cancelled password dialog is no failure. */
- (void)networkBackend:(id<NetworkBackend>)backend didEncounterError:(NSError *)error
{
    if ([[error userInfo][NetworkBackendCancelledKey] boolValue]) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Network Error", @"WLAN extra: alert title")];
        [alert setInformativeText:[error localizedDescription]
            ?: NSLocalizedString(@"The operation failed.", @"WLAN extra: alert text without details")];
        [alert setAlertStyle:NSWarningAlertStyle];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", nil)];
        [NSApp activateIgnoringOtherApps:YES];
        [alert runModal];
    });
}

@end
