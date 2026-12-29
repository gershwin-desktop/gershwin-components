/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The WLAN status item against a stand-in network backend: the
   bundle as built (icons, wlanauth, the access point's package list), the
   icon for each state and signal level, the menu for each state, a scan
   that comes back empty keeping the list (WLANMenuListPolicy), the
   actions reaching the backend off the main thread, and the refresh
   running only while the item is visible, and the menu in German.
   Starts a private Xvfb (the
   toolkit needs a display for its menus); nothing touches a real
   network. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "StatusBarHost.h"
#import "NetworkBackend.h"
#import "MBTestXvfb.h"
#import "MBTestLanguage.h"

@protocol WLANItem
- (instancetype)initWithBackend:(id)backend;
- (void)refresh:(BOOL)forMenu;
- (NSString *)iconName;
- (void)setNoInternetCheck:(BOOL)off;
+ (NSString *)iconNameForSignal:(int)dBm;
@end

/* Answers what the item asks, from any thread, and counts the changes. */
@interface StubBackend : NSObject
@property (atomic) BOOL available, enabled, canTurnOff;
@property (atomic, retain) NSArray *networks;
@property (atomic, retain) WLAN *connected;
@property (atomic) int reads, switches, disconnects;
@property (atomic, retain) WLAN *joined;
@property (atomic, assign) id delegate;
@property (atomic) BOOL onMainThread;
@end

@implementation StubBackend
- (BOOL)isAvailable
{
    self.reads++;
    self.onMainThread = self.onMainThread || [NSThread isMainThread];
    return self.available;
}
- (BOOL)isWLANEnabled
{
    return self.enabled;
}
- (BOOL)setWLANEnabled:(BOOL)on
{
    self.onMainThread = self.onMainThread || [NSThread isMainThread];
    self.enabled = on;
    self.switches++;
    return YES;
}
- (NSArray *)scanForWLANs
{
    return self.networks;
}
- (WLAN *)connectedWLAN
{
    return self.connected;
}
- (BOOL)disconnectFromWLAN
{
    self.disconnects++;
    return YES;
}
- (BOOL)connectToWLAN:(WLAN *)network withPassword:(NSString *)password
{
    self.joined = network;
    return password == nil;
}
- (BOOL)canTurnWLANOff
{
    return self.canTurnOff;
}
@end

/* The portal probe's answer, and the Workspace that is asked to open the
   login page: both stand in, so nothing touches a network or a browser. */
static BOOL portalFound = NO;
static NSString *portalURL = nil;
static int probes = 0;
static NSMutableArray *openedURLs = nil;

static void Probe(id self, SEL selector, void (^completion)(BOOL, NSString *))
{
    probes++;
    completion(portalFound, portalURL);
}

@interface FakeWorkspace : NSObject
@end
@implementation FakeWorkspace
- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url
{
    @synchronized (openedURLs) {
        [openedURLs addObject:[url absoluteString]];
    }
    return YES;
}
@end

static id WorkspaceProxy(id self, SEL selector, NSString *name, NSString *host)
{
    return [[FakeWorkspace new] autorelease];
}

static NSUInteger Opened(void)
{
    @synchronized (openedURLs) {
        return [openedURLs count];
    }
}

static BOOL Wait(BOOL (^condition)(void), NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!condition()) {
        if ([end timeIntervalSinceNow] < 0) {
            return NO;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return YES;
}

static WLAN *Network(NSString *ssid, int signal, WLANSecurityType security, BOOL connected)
{
    WLAN *network = [[WLAN new] autorelease];
    [network setSsid:ssid];
    [network setSignalStrength:signal];
    [network setSecurity:security];
    [network setIsConnected:connected];
    return network;
}

static NSArray *Titles(NSStatusItem *item)
{
    NSMenu *menu = [item menu];
    [(id)[menu delegate] menuNeedsUpdate:menu];
    /* The toolkit titles separators with dashes; they read as empty here. */
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *entry in [menu itemArray]) {
        [titles addObject:[entry isSeparatorItem] ? @"" : [entry title]];
    }
    return titles;
}

static NSMenuItem *Entry(NSStatusItem *item, NSString *title)
{
    Titles(item);
    for (NSMenuItem *entry in [[item menu] itemArray]) {
        if ([[entry title] isEqualToString:title]) {
            return entry;
        }
    }
    return nil;
}

/* A refresh asked for now, and its result on the main thread. */
static BOOL Refreshed(id<WLANItem> wlan, StubBackend *backend, NSString *icon)
{
    int before = backend.reads;
    [wlan refresh:NO];
    return Wait(^BOOL { return backend.reads > before && [[wlan iconName] isEqual:icon]; }, 5);
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSBundle *bundle = [NSBundle bundleWithPath:[[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"../../StatusItems/WLAN/WLAN.bundle"]];
    StubBackend *backend = [[StubBackend new] autorelease];
    backend.canTurnOff = YES;
    id<WLANItem> wlan = nil;
    NSStatusItem *item = nil;

    START_SET("the bundle")
        PASS([bundle load] && [bundle principalClass] != Nil, "WLAN.bundle loads");
        PASS([bundle pathForImageResource:@"wlan-weak-locked"] != nil
             && [bundle pathForImageResource:@"wlan-off"] != nil, "with its icons");
        /* At the top, where its main bundle is the item's, whose strings
           it then reads. */
        PASS([[NSFileManager defaultManager] isExecutableFileAtPath:
                 [[bundle bundlePath] stringByAppendingPathComponent:@"wlanauth"]],
             "and the password helper");
        PASS([bundle pathForResource:@"Dependencies-AccessPoint" ofType:@"plist"] != nil,
             "and the access point's package list");
        wlan = [[[bundle principalClass] alloc] initWithBackend:backend];
        [(id)wlan setNoInternetCheck:YES];
        item = [SBStatusBarItems([NSStatusBar systemStatusBar]) lastObject];
        PASS(item != nil && [item menu] != nil, "its status item has a menu");
        PASS([[[item button] toolTip] isEqual:@"WLAN"], "and a tool tip");
        PASS(Wait(^BOOL { return backend.reads > 0; }, 5), "a visible item reads the state at once");
        PASS(!backend.onMainThread, "off the main thread");
    END_SET("the bundle")

    START_SET("the icon")
        Class cls = [bundle principalClass];
        PASS([[cls iconNameForSignal:-50] isEqual:@"wlan"] && [[cls iconNameForSignal:-51] isEqual:@"wlan-good"]
             && [[cls iconNameForSignal:-60] isEqual:@"wlan-good"] && [[cls iconNameForSignal:-70] isEqual:@"wlan-ok"]
             && [[cls iconNameForSignal:-71] isEqual:@"wlan-weak"], "signal levels: full to -50 dBm, good to -60, ok to -70, weak below");
        PASS([[wlan iconName] isEqual:@"wlan-disabled"] && [[item button] image] != nil,
             "no backend: the grey arcs");
        backend.available = YES;
        PASS(Refreshed(wlan, backend, @"wlan-off"), "the radio off");
        backend.enabled = YES;
        PASS(Refreshed(wlan, backend, @"wlan-disabled"), "on but not joined: grey, no level borrowed");
        backend.networks = @[ Network(@"Home", -65, WLANSecurityWPA2, YES), Network(@"Cafe", -45, WLANSecurityNone, NO) ];
        PASS(Refreshed(wlan, backend, @"wlan-ok"), "joined: the joined network's level");
        backend.networks = @[ Network(@"Home", 0, WLANSecurityWPA2, YES) ];
        PASS(Refreshed(wlan, backend, @"wlan"), "a strength not measured shows full arcs");
    END_SET("the icon")

    START_SET("the menu")
        backend.networks = @[ Network(@"Home", -65, WLANSecurityWPA2, YES), Network(@"Cafe", -45, WLANSecurityNone, NO),
                              Network(@"", -40, WLANSecurityNone, NO) ];
        Refreshed(wlan, backend, @"wlan-ok");
        NSArray *titles = Titles(item);
        PASS([titles containsObject:@"Connected: Home (No Internet)"] && [titles containsObject:@"Signal: -65 dBm"]
             && [titles containsObject:@"Disconnect"], "the joined network, unchecked Internet, its signal");
        NSArray *joinable = [[[item menu] itemArray] filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(id entry, NSDictionary *bindings) {
                return [[entry representedObject] isKindOfClass:[WLAN class]];
            }]];
        PASS(([[joinable valueForKey:@"title"] isEqual:@[ @"Home", @"Cafe" ]]), "the networks with a name");
        PASS([Entry(item, @"Home") state] == NSOnState && [Entry(item, @"Cafe") state] == NSOffState,
             "the joined one ticked");
        PASS([Entry(item, @"Home") image] != nil && [Entry(item, @"Cafe") image] != nil, "each with its icon");
        PASS([titles containsObject:@"Turn WLAN Off"] && [[titles lastObject] isEqual:@"Open Network Preferences..."],
             "Turn WLAN Off, and the Network pane last");
        PASS(![titles containsObject:@"Create Network..."], "no network of its own without the backend's support");

        backend.networks = @[];
        backend.connected = nil;
        int reads = backend.reads;
        [wlan refresh:NO];
        Wait(^BOOL { return backend.reads > reads; }, 5);
        Wait(^BOOL { return NO; }, 0.3);
        titles = Titles(item);
        PASS([titles containsObject:@"Cafe"] && [titles containsObject:@"Connected: Home (No Internet)"],
             "an empty scan keeps the list and the joined network (WLANMenuListPolicy)");

        backend.canTurnOff = NO;
        PASS(![Titles(item) containsObject:@"Turn WLAN Off"], "no Turn WLAN Off where the radio stays on");
        backend.enabled = NO;
        Refreshed(wlan, backend, @"wlan-off");
        titles = Titles(item);
        PASS(([titles isEqual:@[ @"WLAN: Off", @"", @"Turn WLAN On" ]]), "the radio off: Turn WLAN On only");
        backend.available = NO;
        Refreshed(wlan, backend, @"wlan-disabled");
        PASS([Titles(item) isEqual:@[ @"WLAN: Unavailable" ]], "no backend: Unavailable only");
    END_SET("the menu")

    START_SET("the actions")
        backend.available = YES;
        backend.onMainThread = NO;
        Refreshed(wlan, backend, @"wlan-off");
        NSMenuItem *on = Entry(item, @"Turn WLAN On");
        [NSApp sendAction:[on action] to:[on target] from:on];
        PASS(Wait(^BOOL { return backend.switches == 1 && [[wlan iconName] isEqual:@"wlan-disabled"]; }, 5),
             "Turn WLAN On switches the radio and the icon follows");
        backend.networks = @[ Network(@"Home", -55, WLANSecurityWPA2, YES), Network(@"Cafe", -45, WLANSecurityNone, NO) ];
        Refreshed(wlan, backend, @"wlan-good");
        NSMenuItem *cafe = Entry(item, @"Cafe");
        [NSApp sendAction:[cafe action] to:[cafe target] from:cafe];
        PASS(Wait(^BOOL { return [[backend.joined ssid] isEqual:@"Cafe"]; }, 5),
             "an open network is joined without a password");
        NSMenuItem *leave = Entry(item, @"Disconnect");
        [NSApp sendAction:[leave action] to:[leave target] from:leave];
        PASS(Wait(^BOOL { return backend.disconnects == 1; }, 5), "Disconnect leaves it");
        PASS(!backend.onMainThread, "every backend call off the main thread");
    END_SET("the actions")

    START_SET("in German")
        backend.canTurnOff = YES;
        backend.networks = @[ Network(@"Home", -55, WLANSecurityWPA2, YES) ];
        Refreshed(wlan, backend, @"wlan-good");
        MBTestUseLanguage(@"German", bundle);
        NSArray *titles = Titles(item);
        PASS([titles containsObject:@"Verbunden: Home (kein Internet)"]
             && [titles containsObject:@"Trennen"] && [titles containsObject:@"WLAN deaktivieren"]
             && [[titles lastObject] isEqual:@"Einstellungen für Netzwerk öffnen..."],
             "joined: the network, Disconnect, Turn WLAN Off and the pane, in German (%s)",
             [[titles description] UTF8String]);
        NSMenuItem *off = Entry(item, @"WLAN deaktivieren");
        [NSApp sendAction:[off action] to:[off target] from:off];
        PASS(Wait(^BOOL { return [Titles(item) isEqual:@[ @"WLAN: Aus", @"", @"WLAN aktivieren" ]]; }, 5),
             "the radio off (%s)", [[Titles(item) description] UTF8String]);
        PASS([[bundle localizedStringForKey:@"Connect to \"%@\"" value:nil table:nil]
                 isEqual:@"Mit „%@“ verbinden"], "and the password helper's title");
        MBTestUseLanguage(@"English", bundle);
    END_SET("in German")

    START_SET("a login page")
        openedURLs = [NSMutableArray new];
        Class detector = NSClassFromString(@"CaptivePortalDetector");
        method_setImplementation(class_getClassMethod(detector,
            NSSelectorFromString(@"checkForCaptivePortalWithCompletion:")), (IMP)(void (*)(void))Probe);
        method_setImplementation(class_getClassMethod(detector,
            NSSelectorFromString(@"checkForCaptivePortalForceWithCompletion:")), (IMP)(void (*)(void))Probe);
        method_setImplementation(class_getClassMethod([NSConnection class],
            @selector(rootProxyForConnectionWithRegisteredName:host:)), (IMP)WorkspaceProxy);
        [(id)wlan setNoInternetCheck:NO];
        backend.available = YES;
        backend.enabled = YES;
        portalFound = YES;
        backend.networks = @[ Network(@"Hotel", -55, WLANSecurityNone, YES) ];
        Refreshed(wlan, backend, @"wlan-good");
        Wait(^BOOL { return NO; }, 0.3);
        PASS(probes > 0 && Opened() == 0, "a portal that names no page opens nothing");
        portalURL = @"http://portal.example.net/login";
        Refreshed(wlan, backend, @"wlan-good");
        PASS(Wait(^BOOL { return Opened() == 1; }, 5)
             && [openedURLs containsObject:@"http://portal.example.net/login"],
             "a later refresh asks again and the Workspace opens the page");
        Refreshed(wlan, backend, @"wlan-good");
        Wait(^BOOL { return NO; }, 0.3);
        PASS(Opened() == 1, "the page is opened once per network");
        portalFound = NO;
        backend.networks = @[ Network(@"Office", -55, WLANSecurityWPA2, YES) ];
        Refreshed(wlan, backend, @"wlan-good");
        Wait(^BOOL { return NO; }, 0.3);
        int before = probes;
        Refreshed(wlan, backend, @"wlan-good");
        Wait(^BOOL { return NO; }, 0.3);
        PASS(probes == before, "a network that reaches the Internet is not probed again");
        [(id)wlan setNoInternetCheck:YES];
    END_SET("a login page")

    START_SET("refresh only while shown")
        [item setVisible:NO];
        Wait(^BOOL { return NO; }, 0.3);
        int reads = backend.reads;
        [item setVisible:YES];
        PASS(Wait(^BOOL { return backend.reads > reads; }, 5), "shown again, it reads at once");
        [item setVisible:NO];
        [item setVisible:YES];
    END_SET("refresh only while shown")

    [(id)wlan release];
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
