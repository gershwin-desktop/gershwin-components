/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GNUStepMenuImporter.h"
#import "MenuDOWorker.h"
#import "MenuInfoSubmenu.h"
#import "MenuProcessLiveness.h"
#import "MenuQuitController.h"
#import "MenuQuitPolicy.h"
#import "MenuRunLoopModes.h"
#import "GNUStepMenuActionHandler.h"
#import "AppMenuWidget.h"
#import "MenuUtils.h"
#import "MenuShortcutItems.h"
#import "X11ShortcutManager.h"
#import "DBusMenuShortcutParser.h"
#import <Foundation/NSConnection.h>
#import "MenuPushGate.h"
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <dispatch/dispatch.h>
#import <time.h>
#import <X11/Xlib.h>
#import <signal.h>
#import <errno.h>

/* The first menu of a program's bar is its application menu, named after
   it (the title of the program's main menu); items the program's theme
   left in the bar itself are gathered there first, a Quit kept in File
   moves there, and a GNUstep program keeps an Info submenu there, which
   goes. */
static void GNUStepInlineInfoSubmenu(NSMenu *bar)
{
    MenuGatherApplicationMenu(bar, [bar title]);
    MenuMoveQuitToApplicationMenu(bar, [bar title]);
    if ([bar numberOfItems] == 0) {
        return;
    }
    NSMenuItem *first = [bar itemAtIndex:0];
    if ([first hasSubmenu]) {
        MenuInlineInfoSubmenu([first submenu], [first title]);
    }
}

static NSString *const kGershwinMenuClientNamePrefix = @"io.github.gershwin-desktop.MenuClient";

/* The pid in a menu client's name (<prefix>.<pid>), 0 for another name. */
static pid_t MenuPushClientPID(id clientName)
{
    if (![clientName isKindOfClass:[NSString class]]
        || ![clientName hasPrefix:[kGershwinMenuClientNamePrefix stringByAppendingString:@"."]]) {
        return 0;
    }
    return (pid_t)[[clientName substringFromIndex:[kGershwinMenuClientNamePrefix length] + 1]
                      integerValue];
}

/* Gates for the pushes programs send (see MenuPushGate.h).  GWorkspace can
   push thousands of times per second, and each full push serialises a
   property list.  Menu updates pass every 100 ms per source, enabled and
   state updates every 50 ms; windows and programs' own menus each have
   their own sources, so one never holds back another. */
static MenuPushGate *MenuPushGateFor(NSString *kind)
{
    static NSDictionary *gates;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gates = @{
            @"windowMenu": [[MenuPushGate alloc] initWithInterval:0.1],
            @"windowState": [[MenuPushGate alloc] initWithInterval:0.05],
            @"applicationMenu": [[MenuPushGate alloc] initWithInterval:0.1],
            @"applicationState": [[MenuPushGate alloc] initWithInterval:0.05],
        };
    });
    return [gates objectForKey:kind];
}

/* Whether a push from source passes the gate of kind now.  One that must
   wait runs `again` on the main queue when its time comes, unless a newer
   push from source came meanwhile or the program named by clientName has
   ended since; a push whose data is a proxy cannot wait, so pass nil. */
static BOOL MenuPushPasses(NSString *kind, id<NSCopying> source, id clientName,
                           void (^again)(void))
{
    return [MenuPushGateFor(kind) passPushFrom:source
                                       program:^pid_t {
                                           return MenuPushClientPID(clientName);
                                       }
                                         queue:dispatch_get_main_queue()
                                         again:again];
}

/* The source a window push comes from. */
static id<NSCopying> MenuPushWindowSource(id windowId)
{
    if ([windowId isKindOfClass:[NSNumber class]]) {
        return @([(NSNumber *)windowId unsignedLongValue]);
    }
    return @0;
}

/* The source a program's push comes from. */
static id<NSCopying> MenuPushClientSource(id clientName)
{
    if ([clientName isKindOfClass:[NSString class]]) {
        return [NSString stringWithString:(NSString *)clientName];
    }
    return @"";
}

/* Whether a push's data can be kept to apply later: proxies cannot. */
static BOOL MenuPushDataKeepable(id menuData)
{
    return [menuData isKindOfClass:[NSDictionary class]] && ![menuData isProxy];
}

/* ============================================================
   PER-WINDOW PROXY MATERIALIZATION CACHE  -  DO NOT REMOVE!
   ============================================================

   Background:
   -----------
   GWorkspace talks to Menu.app via GNUstep Distributed Objects (DO).  A DO
   server always RECEIVES its parameters as proxies unless the sender explicitly
   declares the parameters with 'bycopy' AND was compiled with a protocol header
   that includes that qualifier.  Even when the protocol declares 'bycopy', older
   GWorkspace builds without the updated header still send proxies.

   Walking a proxy NSDictionary that contains an entire app menu tree (the
   "menuData" parameter) triggers a synchronous round-trip IPC call for every
   key access.  For a large app like Workspace or GWorkspace with 100+ items
   across multiple submenus, this takes ~1 second PER CALL.

   The problem:
   ------------
   GWorkspace fires updateMenuForWindow: thousands of times per second during a
   window switch.  Without a guard, EVERY call would walk the proxy tree, locking
   the DO receive thread for seconds and spiking the CPU to 100%.

   The solution:
   -------------
   On the first updateMenuForWindow: call for a window we materialize the proxy
   ONCE by serialising it through NSPropertyListSerialization (which walks the
   proxy tree in one batch, minimising IPC round-trips).  The resulting local
   NSDictionary is stored in lastMenuDataByWindow.

   All subsequent updateMenuForWindow: calls for the SAME window that arrive with
   proxy data are dropped immediately (the guard below).  The menu structure does
   not change while a window is alive; only enabled states change, and those are
   delivered via updateMenuEnabledStatesForWindow: which has its own cheaper path.

   The cache entry is cleared in unregisterWindow: so that when an app closes
   and reopens its window, the next updateMenuForWindow: call materializes fresh
   data instead of skipping it.

   CRITICAL OWNERSHIP RULE:
   ------------------------
   _materializationTimeByWindow is written ONLY by updateMenuForWindow:.
   updateMenuEnabledStatesForWindow: MUST NOT write to it.  If a state-update
   call arrives before the full menu update (common with Chrome/Chromium and
   other fast-starting apps), writing to _materializationTimeByWindow from the
   state-update path would cause updateMenuForWindow: to see the window as
   "already cached" and skip the full proxy walk - leaving the window with no
   menu in menusByWindow forever.

   If you ever feel tempted to remove this cache:
   - CPU will spike to 95–100% every time any GNUstep app gains focus.
   - All GNUstep app menus will be unusably slow to appear.
   - The system will feel completely broken to the user.
   DO NOT REMOVE THIS CACHE. */
static NSMutableDictionary *_materializationTimeByWindow;

static NSString *const kGershwinMenuServerName = @"io.github.gershwin-desktop.MenuServer";

@interface GNUStepMenuImporter ()
@property (nonatomic, strong) NSMutableDictionary *menusByWindow;
@property (nonatomic, strong) NSMutableDictionary *clientNamesByWindow;
@property (nonatomic, strong) NSMutableDictionary *lastMenuDataByWindow;
// Window -> NSTimeInterval of the last successful enabled/state refresh or
// push.  Lets the click path skip the synchronous DO pull when states are
// known to be current, so repeated menu opens are lag-free.
@property (nonatomic, strong) NSMutableDictionary *lastStateRefreshByWindow;
// Application-level menus, keyed by clientName ("io.github.gershwin-desktop.MenuClient.<pid>").
// These back the menu bar for windowless frontmost apps.  clientPidByClientName
// lets us advertise the set of menu-bearing apps to the WM (root property
// _MENU_APPLICATIONS) so Alt-Tab can list windowless apps.
@property (nonatomic, strong) NSMutableDictionary *menusByClient;
@property (nonatomic, strong) NSMutableDictionary *clientPidByClientName;
@property (nonatomic, strong) NSMutableDictionary *lastApplicationMenuDataByClient;
@property (nonatomic, strong) NSMutableDictionary *lastApplicationStateRefreshByClient;
@property (nonatomic, strong) NSConnection *menuServerConnection;
// Workaround: retry attempts when registering DO server fails
@property (nonatomic) NSInteger registerRetryAttempts;
- (void)_sendMenuBarTrackingToClient:(NSArray *)clientAndPort;
@end

/* What a rebuild of the menu bar shows: titles, separators, shortcuts and
   submenus.  Enabled and check states are left out; they are applied to the
   displayed menu in place. */
static id _menuStructure(NSDictionary *menuData)
{
    NSMutableArray *structure = [NSMutableArray array];
    for (NSDictionary *item in [menuData objectForKey:@"items"]) {
        NSDictionary *submenu = [item objectForKey:@"submenu"];
        [structure addObject:@[[item objectForKey:@"title"] ?: @"",
                               [item objectForKey:@"isSeparator"] ?: @NO,
                               [item objectForKey:@"keyEquivalent"] ?: @"",
                               [item objectForKey:@"keyEquivalentModifierMask"] ?: @0,
                               submenu ? _menuStructure(submenu) : (id)[NSNull null]]];
    }
    return structure;
}

/* Windows whose menu the client says is complete (the toolkit modules for GTK and
   Qt read the program's own menu bar).  Guarded by @synchronized. */
static NSMutableSet *_authoritativeWindows(void)
{
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [[NSMutableSet alloc] init]; });
    return set;
}

/* Carries one menu item's action for a global shortcut: the client is asked
   to activate the item exactly as if it had been chosen in the menu bar. */
@interface GNUStepShortcutTarget : NSObject
{
    NSString *_title;
    NSDictionary *_info;
}
- (instancetype)initWithTitle:(NSString *)title info:(NSDictionary *)info;
- (void)fire:(id)sender;
@end

@implementation GNUStepShortcutTarget

- (instancetype)initWithTitle:(NSString *)title info:(NSDictionary *)info
{
    if ((self = [super init])) {
        _title = [title copy];
        _info = [info copy];
    }
    return self;
}

- (void)fire:(id)sender
{
    (void)sender;
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:_title ?: @"" action:NULL keyEquivalent:@""];
    [item setRepresentedObject:_info];
    [GNUStepMenuActionHandler performMenuAction:item];
}

@end

@implementation GNUStepMenuImporter

/* An application sends an item's icon, and any state image of its own, as
   PNG data; the standard check and dash are left to the theme. */
+ (void)applyImagesFromItemData:(NSDictionary *)itemData toItem:(NSMenuItem *)menuItem
{
    NSArray *keys = @[@"image", @"onStateImage", @"mixedStateImage", @"offStateImage"];
    for (NSString *key in keys) {
        id data = [itemData objectForKey:key];
        if (![data isKindOfClass:[NSData class]]) {
            continue;
        }
        NSImage *image = [[NSImage alloc] initWithData:data];
        if (image == nil) {
            continue;
        }
        if ([key isEqualToString:@"image"]) {
            [menuItem setImage:image];
        } else if ([key isEqualToString:@"onStateImage"]) {
            [menuItem setOnStateImage:image];
        } else if ([key isEqualToString:@"mixedStateImage"]) {
            [menuItem setMixedStateImage:image];
        } else {
            [menuItem setOffStateImage:image];
        }
    }
}

static GNUStepMenuImporter *sSharedImporter = nil;

/* Menu item actions (GNUStepMenuActionHandler) resolve the client by name.
 * The items shown may still carry a client name from a previous app instance
 * (X reuses window IDs), so the handler asks us for the CURRENT client for the
 * window - the authoritative mapping from the last accepted menu push. */
+ (NSString *)currentClientNameForWindow:(unsigned long)windowId
{
    if (sSharedImporter == nil) return nil;
    return [sSharedImporter.clientNamesByWindow objectForKey:
      [NSNumber numberWithUnsignedLong:windowId]];
}

/* Number of windows that currently have a cached menu tree.  Used by the CPU
   profiler to detect unbounded growth from windows that closed without
   unregistering.  Must stay bounded thanks to reconcileMenusWithLiveWindows. */
+ (NSUInteger)cachedMenuCount
{
    if (sSharedImporter == nil) return 0;
    return [sSharedImporter.menusByWindow count];
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        sSharedImporter = self;
        _menusByWindow = [[NSMutableDictionary alloc] init];
        _clientNamesByWindow = [[NSMutableDictionary alloc] init];
        _lastMenuDataByWindow = [[NSMutableDictionary alloc] init];
        _lastStateRefreshByWindow = [[NSMutableDictionary alloc] init];
        _menusByClient = [[NSMutableDictionary alloc] init];
        _clientPidByClientName = [[NSMutableDictionary alloc] init];
        _lastApplicationMenuDataByClient = [[NSMutableDictionary alloc] init];
        _lastApplicationStateRefreshByClient = [[NSMutableDictionary alloc] init];

        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            _materializationTimeByWindow = [[NSMutableDictionary alloc] init];
        });

        // Register the GNUstep menu server immediately so apps can connect
        // This must happen early, before any GNUstep apps try to connect
        [self registerService];

        /* Reconcile cached menu state against live X windows periodically so
           windows that close without unregistering (crash, no DO unregister)
           do not accumulate in menusByWindow forever.  The sweep is cheap: a
           per-window XGetWindowAttributes existence check. */
        [NSTimer scheduledTimerWithTimeInterval: 30.0
                                         target: self
                                       selector: @selector(reconcileMenusWithLiveWindows)
                                       userInfo: nil
                                        repeats: YES];
    }
    return self;
}

#pragma mark - MenuProtocolHandler

- (BOOL)connectToDBus
{
    return [self registerService];
}

- (BOOL)registerService
{
    if (self.menuServerConnection && [self.menuServerConnection isValid]) {
        return YES;
    }

    /* Use a dedicated NSConnection, NOT [NSConnection defaultConnection].
       The default connection is a process-wide singleton: once a name is
       registered on it, a later registerName: for the same name is a no-op
       even if a name-server restart wiped the registry - so a lost
       MenuServer registration could never be recovered.  A fresh connection
       re-registers cleanly. */
    NSConnection *connection = [[NSConnection alloc] init];
    [connection setRootObject:self];

    BOOL registered = NO;
    @try {
        registered = [connection registerName:kGershwinMenuServerName];
    } @catch (NSException *e) {
        registered = NO;
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception while registering server name: %@", e);
    }

    if (registered) {
        self.menuServerConnection = connection;
    } else {
        connection = nil;
    }

    if (!registered) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Failed to register GNUstep menu server name %@", kGershwinMenuServerName);
        // Schedule retries with exponential backoff and proactively scan clients as a fallback
        [self scheduleRegisterRetryWithAttempt:1];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self scanForExistingMenuServices];
        });
        return NO;
    }

    // Serve the menu server while a menu is open too (see MenuRunLoopModes.h)
    NSPort *receivePort = [connection receivePort];
    if (receivePort && [receivePort isKindOfClass:[NSPort class]]) {
        @try {
            MenuServeConnectionInMenuModes(connection);
        } @catch (NSException *e) {
            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception adding receive port to run loop: %@", e);
        }
    }

    NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Registered GNUstep menu server as %@ with receive port added to run loop", kGershwinMenuServerName);

    // Immediately attempt to import menus for already-mapped windows (Desktop, etc.)
    dispatch_async(dispatch_get_main_queue(), ^{
        [self scanForExistingMenuServices];
    });

    /* Keep the registration alive across name-server restarts.  The first
       verification runs after a delay so startup lookups are not disturbed. */
    [self performSelector: @selector(scheduleMenuServerVerification)
               withObject: nil
               afterDelay: 5.0];

    return YES;
}

#pragma mark - Register retry fallback

- (void)scheduleRegisterRetryWithAttempt:(NSInteger)attempt
{
    const NSInteger MAX_ATTEMPTS = 6;
    if (attempt > MAX_ATTEMPTS) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Abandoning register retries after %ld attempts", (long)attempt - 1);
        return;
    }

    NSTimeInterval delay = MIN(30.0, pow(2.0, attempt));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        /* On the worker for Distributed Objects: the retry may register
           the default connection of the thread it runs on, which must not
           end with a thread of the dispatch library (MenuDOWorker.h). */
        MenuDOWorkerPerform(^{
            [self attemptRegisterRetry:attempt];
        });
    });
}

- (void)attemptRegisterRetry:(NSInteger)attempt
{
    @try {
        // If already have a valid connection, avoid re-registering
        if (self.menuServerConnection && [self.menuServerConnection isValid]) {
            // It may still not be registered; try a lightweight register to be safe
            NSConnection *conn = self.menuServerConnection;
            BOOL registered = NO;
            @try {
                registered = [conn registerName:kGershwinMenuServerName];
            } @catch (NSException *e) {
                registered = NO;
            }
            if (registered) {
                // Add receive port on main thread
                NSPort *receivePort = [conn receivePort];
                if (receivePort && [receivePort isKindOfClass:[NSPort class]]) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        @try {
                            MenuServeConnectionInMenuModes(conn);
                        } @catch (NSException *ex) {
                            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception adding receive port during retry: %@", ex);
                        }
                    });
                }
                NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Successfully registered GNUstep menu server after %ld attempts", (long)attempt);
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self scanForExistingMenuServices];
                });
                return;
            }
        }

        NSConnection *connection = self.menuServerConnection ?: [NSConnection defaultConnection];
        [connection setRootObject:self];

        BOOL registered = NO;
        @try {
            registered = [connection registerName:kGershwinMenuServerName];
        } @catch (NSException *e) {
            registered = NO;
            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception while retrying register: %@", e);
        }

        if (registered) {
            self.menuServerConnection = connection;
            NSPort *receivePort = [connection receivePort];
            if (receivePort && [receivePort isKindOfClass:[NSPort class]]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    @try {
                        MenuServeConnectionInMenuModes(connection);
                    } @catch (NSException *e) {
                        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception adding receive port during retry: %@", e);
                    }
                });
            }
            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Successfully registered GNUstep menu server after %ld attempts", (long)attempt);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self scanForExistingMenuServices];
            });
            return;
        } else {
            [self scheduleRegisterRetryWithAttempt:attempt + 1];
        }
    } @catch (NSException *e) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception in attemptRegisterRetry: %@", e);
        [self scheduleRegisterRetryWithAttempt:attempt + 1];
    }
}

/* Verify that our MenuServer registration still exists on the DO name server
   and re-register if it vanished.  A name-server restart (gdnc) wipes the
   whole names registry but the NSConnection object stays valid, so neither
   registerService: nor NSConnectionDidDieNotification notices the loss - the
   result is that Menu.app can no longer be found and NO GNUstep app shows an
   app menu.  Check by re-resolving the name; if the lookup fails, drop the
   stale connection and register fresh.  Runs on a timer so any user's desktop
   recovers automatically. */
- (void)verifyMenuServerRegistration
{
    @try {
        NSConnection *found = [NSConnection connectionWithRegisteredName:
            kGershwinMenuServerName host: @""];
        if (found) {
            [found invalidate];
            /* Registration is alive.  Reschedule so the check keeps running
               (the timer is non-repeating). */
            [self scheduleMenuServerVerification];
            return;
        }
        /* The name is gone - our connection's registration was lost.  Drop the
           stale connection so registerService: creates a fresh one. */
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: MenuServer registration lost - re-registering");
        [self.menuServerConnection invalidate];
        self.menuServerConnection = nil;
        [self registerService];
        [self scheduleMenuServerVerification];
    } @catch (NSException *e) {
        /* Lookup threw - the name server itself may be restarting.  Try again
           on the next tick. */
        [self scheduleMenuServerVerification];
    }
}

- (void)scheduleMenuServerVerification
{
    /* Low frequency: a name-server restart is a rare event and the lookup is
       cheap, but polling every second would waste CPU for nothing. */
    [NSTimer scheduledTimerWithTimeInterval: 30.0
                                     target: self
                                   selector: @selector(verifyMenuServerRegistration)
                                   userInfo: nil
                                    repeats: NO];
}

#pragma mark - Stale-window reconcile

/* Purge menu state for windows that no longer exist in X.  Menu entries are
   only removed by unregisterWindow:, which relies on the client app calling
   the DO unregister when it closes a window.  Apps that crash, or that close
   a window without unregistering, leave their menu tree cached in
   menusByWindow forever.  Over a long session this grows RSS unboundedly and
   turns every app-switch menu replacement (menusByWindow[windowId] = menu)
   into a deep dealloc storm of the replaced tree on the main thread.  Run
   periodically and drop entries whose X window is gone. */
- (void)reconcileMenusWithLiveWindows
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reconcileMenusWithLiveWindows];
        });
        return;
    }

    NSArray *keys = [self.menusByWindow allKeys];
    NSMutableArray *staleKeys = [NSMutableArray array];
    for (NSNumber *windowKey in keys) {
        unsigned long windowId = [windowKey unsignedLongValue];
        if (windowId != 0 && ![MenuUtils isWindowValid:windowId]) {
            [staleKeys addObject:windowKey];
        }
    }

    if ([staleKeys count] > 0) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Reconcile purging %lu stale window(s)",
              (unsigned long)[staleKeys count]);
        for (NSNumber *windowKey in staleKeys) {
            [self forgetWindow:windowKey];
        }
    }

    /* Drop application-level menus whose owning process has exited.  A
       windowless app can disappear without sending unregisterApplication:
       (crash, SIGKILL); without this sweep its menu stays in menusByClient,
       on show in the bar, and the Alt-Tab menu-app list goes stale.  It runs
       whether or not a window went stale: such an app has no window. */
    [self reconcileApplicationMenusWithLiveProcesses];
}

/* Remove app-level menus for clients whose process is no longer alive. */
- (void)reconcileApplicationMenusWithLiveProcesses
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reconcileApplicationMenusWithLiveProcesses];
        });
        return;
    }

    NSArray *clientNames = [self.menusByClient allKeys];
    NSMutableArray *deadClients = [NSMutableArray array];
    for (NSString *clientName in clientNames) {
        NSNumber *pidNum = [self.clientPidByClientName objectForKey:clientName];
        if (!pidNum || [pidNum unsignedIntValue] == 0) {
            continue;
        }
        if (!MenuProcessIsAlive([pidNum intValue])) {
            [deadClients addObject:clientName];
        }
    }

    if ([deadClients count] == 0) {
        return;
    }
    for (NSString *clientName in deadClients) {
        [self removeApplicationMenuForClient:clientName];
    }
    NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Reconcile purged %lu stale application menu(s)",
          (unsigned long)[deadClients count]);
}

/* Menu bars of GTK and Qt programs are also offered by the D-Bus and GTK protocols
   (their windows carry the properties for those); the menu the toolkit module
   pushed is the complete one and wins, as long as it belongs to the process that
   owns the window (see forgetMenusOfPreviousOwnerOfWindow:). */
- (BOOL)menuIsAuthoritativeForWindow:(unsigned long)windowId
{
    BOOL authoritative;
    @synchronized (_authoritativeWindows()) {
        authoritative = [_authoritativeWindows() containsObject:@(windowId)];
    }
    return authoritative && [self findCachedMenuForWindow:windowId]
        && ![self forgetMenusOfPreviousOwnerOfWindow:windowId];
}

/* A cached menu is only used while it still belongs to the process that owns
   the window (see forgetMenusOfPreviousOwnerOfWindow:). */
- (BOOL)hasMenuForWindow:(unsigned long)windowId
{
    if ([self findCachedMenuForWindow:windowId]
        && ![self forgetMenusOfPreviousOwnerOfWindow:windowId]) {
        return YES;
    }
    [self requestMenuFromOwnerOfWindow:windowId];
    return NO;
}

/* The X server hands a disconnected client's window IDs to the next client,
   so a relaunched app's window can show up under an ID whose cached menu
   belongs to the instance that just quit - also through the copies that
   findCachedMenuForWindow: makes under a parent window's ID, which later
   pushes never update.  Such a menu would send its actions to the dead
   process, which drops them.  If the window now belongs to another process,
   forget every window menu of the cached client: an ID is only reused once
   its client has disconnected, so all of its windows are gone.  Returns YES
   if the cached menu was stale. */
- (BOOL)forgetMenusOfPreviousOwnerOfWindow:(unsigned long)windowId
{
    NSString *cachedClient = [self.clientNamesByWindow objectForKey:@(windowId)];
    pid_t owner = [MenuUtils getWindowPID:windowId];

    /* Without _NET_WM_PID the owner cannot be compared. */
    if (cachedClient == nil || owner == 0
        || [cachedClient isEqualToString:[self _clientNameForPID:owner]]) {
        return NO;
    }
    for (NSNumber *key in [self.clientNamesByWindow allKeysForObject:cachedClient]) {
        [self forgetWindow:key];
    }
    return YES;
}

/* Drop everything cached for one window. */
- (void)forgetWindow:(NSNumber *)windowKey
{
    @synchronized (_authoritativeWindows()) {
        [_authoritativeWindows() removeObject:windowKey];
    }
    [self.menusByWindow removeObjectForKey:windowKey];
    [self.clientNamesByWindow removeObjectForKey:windowKey];
    [self.lastMenuDataByWindow removeObjectForKey:windowKey];
    [self.lastStateRefreshByWindow removeObjectForKey:windowKey];

    /* Clear the materialization cache for this window so that if the window
       reopens (same or new app instance), the next updateMenuForWindow: call
       performs a fresh proxy materialization instead of skipping it.  Keys are
       "<windowId>:<clientName>", so remove every entry for this window. */
    @synchronized (_materializationTimeByWindow) {
        NSString *prefix = [NSString stringWithFormat:@"%lu:",
                                      [windowKey unsignedLongValue]];
        NSArray *keys = [_materializationTimeByWindow allKeys];
        for (NSString *k in keys) {
            if ([k hasPrefix:prefix])
                [_materializationTimeByWindow removeObjectForKey:k];
        }
    }
}

- (BOOL)findCachedMenuForWindow:(unsigned long)windowId
{
    NSNumber *key = [NSNumber numberWithUnsignedLong:windowId];
    if ([self.menusByWindow objectForKey:key]) {
        return YES;
    }

    /* Also check with alternative NSNumber representations -
     * Distributed Objects may store the key with a different
     * underlying numeric type. */
    for (NSNumber *storedKey in self.menusByWindow) {
        if ([storedKey unsignedLongValue] == windowId) {
            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Found menu for window %lu via numeric comparison (key type mismatch: stored=%@ lookup=%@)",
                  windowId, [storedKey className], [key className]);
            /* Re-store under the canonical key so future lookups are fast */
            self.menusByWindow[key] = self.menusByWindow[storedKey];
            self.clientNamesByWindow[key] = self.clientNamesByWindow[storedKey];
            return YES;
        }
    }
    
    /* Check whether any of our stored GNUstep windows are children of this
     * X11 window.  GNUstep's X11 backend creates child windows for its NSWindow
     * content areas, so the top-level X11 window (returned by _NET_ACTIVE_WINDOW)
     * is often the PARENT of the window ID that GNUstep's windowDevice: returns.
     * Menu.app looks up menus by the active X11 window ID, but Eau registers
     * menus under the child window ID.  This mismatch causes Menu.app to never
     * find the menu for focused GNUstep windows.
     *
     * We fix this by walking the X11 window tree: for each stored GNUstep window,
     * we climb up to its ancestors.  If any ancestor matches the requested
     * windowId, we have a match and re-key the cache entries under windowId. */
    /* A switch asks about the same window several times in a row (the switch
       context, the load, the importers' checks) and the walk below costs a
       few round trips per stored window.  A miss is remembered for a second,
       and only while the stored windows are the same. */
    static NSNumber *missedWindow = nil;
    static NSSet *missedWithKeys = nil;
    static NSTimeInterval missedUntil = 0;
    NSSet *storedKeys = [NSSet setWithArray:[self.menusByWindow allKeys]];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if ([missedWindow isEqual:key] && now < missedUntil
        && [missedWithKeys isEqualToSet:storedKeys]) {
        return NO;
    }

    {
      Display *dpy = [MenuUtils sharedDisplay];
      if (dpy) {
        Window root = 0;
        /* Collect stored IDs in a separate array to avoid mutation during iteration. */
        NSArray *candidates = [self.menusByWindow allKeys];
        for (NSNumber *storedKey in candidates) {
          unsigned long childWin = [storedKey unsignedLongValue];
          Window w = (Window)childWin;
          /* Walk up the window tree: w → parent → grandparent → ... */
          while (w != None) {
            Window currentRoot, parent;
            Window *children;
            unsigned int nchildren;
            if (XQueryTree(dpy, w, &currentRoot, &parent, &children, &nchildren)) {
              if (children) XFree(children);
              root = currentRoot;
              if (parent == (Window)windowId || parent == root) {
                /* Found direct parent match (or hit root → no match this branch). */
                if (parent == (Window)windowId) {
                  NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Found GNUstep window 0x%lx as child of requested window 0x%lx", childWin, windowId);
                  self.menusByWindow[key] = self.menusByWindow[storedKey];
                  self.clientNamesByWindow[key] = self.clientNamesByWindow[storedKey];
                  return YES;
                }
                break; /* hit root, no need to continue */
              }
              w = parent;
            } else {
              break;
            }
          }
        }
      }
    }

    missedWindow = key;
    missedWithKeys = storedKeys;
    missedUntil = now + 1.0;
    return NO;
}

/* A new GNUstep app window may appear before it has pushed its menu, so ask
   the window's owner for it. */
- (void)requestMenuFromOwnerOfWindow:(unsigned long)windowId
{
    pid_t pid = [MenuUtils getWindowPID:windowId];
    if (pid != 0) {
        NSString *clientName = [self _clientNameForPID:pid];
        
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Probing GNUstep client %@ for window %lu", clientName, windowId);

        /* Off the main thread, to keep a window switch from waiting on the
           lookup, and on the worker for Distributed Objects, whose
           connection never goes away with its thread (MenuDOWorker.h). */
        MenuDOWorkerPerform(^{
            @autoreleasepool {
                @try {
                    NSConnection *connection = [NSConnection connectionWithRegisteredName:clientName host:nil];
                    if (connection && [connection isValid]) {
                        /* Cache the connection so the main-thread state refresh can
                           use it without a blocking name lookup (which would wedge
                           the menu bar if this client is stalled). */
                        [GNUStepMenuActionHandler cacheConnection:connection forClient:clientName];
                        /* The probes share one thread: a stalled program
                           must not hold up the others for long. */
                        [connection setRequestTimeout:2.0];
                        [connection setReplyTimeout:2.0];
                        id proxy = [connection rootProxy];
                        if (proxy) {
                            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Connected to %@ for window %lu", clientName, windowId);

                            @try {
                                [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
                            } @catch (NSException *e) {
                                // Protocol might not be known or needed depending on runtime
                            }
                        
                            // Request update
                            [(id)proxy requestMenuUpdateForWindow:@(windowId)];
                        } else {
                            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Failed to get root proxy for client %@", clientName);
                        }
                    } else {
                        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Failed to connect to client name %@", clientName);
                    }
                } @catch (NSException *e) {
                    NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Exception probing client %@: %@", clientName, e);
                }
            }
        });
    } else {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Could not determine PID for window %lu", windowId);
    }
}

- (NSMenu *)getMenuForWindow:(unsigned long)windowId
{
    return [self.menusByWindow objectForKey:@(windowId)];
}

- (void)activateMenuItem:(NSMenuItem *)menuItem forWindow:(unsigned long)windowId
{
    if (!menuItem) {
        return;
    }

    [GNUStepMenuActionHandler performMenuAction:menuItem];
}

- (void)registerWindow:(unsigned long)windowId
           serviceName:(NSString *)serviceName
            objectPath:(NSString *)objectPath
{
    (void)windowId;
    (void)serviceName;
    (void)objectPath;
    // GNUstep menus are pushed via updateMenuForWindow:menuData:clientName:
}

- (void)unregisterWindow:(unsigned long)windowId
{
    [self forgetWindow:@(windowId)];

    if (self.appMenuWidget && self.appMenuWidget.currentWindowId == windowId) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Current menu window %lu unregistered - refreshing menu", windowId);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.appMenuWidget updateForActiveWindow];
        });
    }
}

- (void)scanForExistingMenuServices
{
    NSDebugLog(@"GNUStepMenuImporter: scanForExistingMenuServices STARTED");

    // Get all visible windows; attempt to contact any GNUstep clients that may be
    // associated with those windows by PID. If we can reach a client, ask it to
    // push its current menu for that window via requestMenuUpdateForWindow:.
    // The per-window probe (PID lookup + blocking DO name lookup + DO call) is
    // dispatched to a background queue so the main thread is never stalled by
    // connectionWithRegisteredName:, which can block for a long time if the DO
    // name server is slow or a stale registration is being resolved.
    NSArray *allWindows = [MenuUtils getAllWindows];
    if (!allWindows || [allWindows count] == 0) {
        NSDebugLog(@"GNUStepMenuImporter: No windows to scan");
        return;
    }

    NSUInteger probesDispatched = 0;
    for (NSNumber *windowNum in allWindows) {
        unsigned long windowId = [windowNum unsignedLongValue];

        // Skip if we already have a menu for this window
        if ([self.menusByWindow objectForKey:windowNum]) {
            continue;
        }

        probesDispatched++;
        /* A blocking DO name lookup must never run on the main thread, or
           the bar freezes while a window switch is processed; the worker
           runs the probes one after another (MenuDOWorker.h). */
        MenuDOWorkerPerform(^{
            @autoreleasepool {
                // Try to determine PID for the window
                pid_t pid = [MenuUtils getWindowPID:windowId];
                if (pid == 0) {
                    // Not all windows provide PID - skip
                    return;
                }

                NSString *clientName = [self _clientNameForPID:pid];
                NSDebugLog(@"GNUStepMenuImporter: Found window %@ (pid: %d) - probing client %@", windowNum, pid, clientName);

                @try {
                    NSConnection *connection = [NSConnection connectionWithRegisteredName:clientName host:nil];
                    if (connection && [connection isValid]) {
                        /* Cache for the main-thread refresh path (avoids a blocking
                           DO name lookup if this client stalls later). */
                        [GNUStepMenuActionHandler cacheConnection:connection forClient:clientName];
                        /* The probes share one thread: a stalled program
                           must not hold up the others for long. */
                        [connection setRequestTimeout:2.0];
                        [connection setReplyTimeout:2.0];
                        id proxy = [connection rootProxy];
                        if (proxy) {
                            // Tell the proxy which protocol it implements so selectors are known
                            @try {
                                [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
                            } @catch (NSException *e) {
                                NSDebugLog(@"GNUStepMenuImporter: Failed to set protocol for proxy of %@: %@", clientName, e);
                            }

                            // Ask client to send its menu for this window
                            @try {
                                NSDebugLog(@"GNUStepMenuImporter: Requesting menu update from client %@ for window %lu", clientName, windowId);
                                [(id)proxy requestMenuUpdateForWindow:@(windowId)];
                            } @catch (NSException *e) {
                                NSDebugLog(@"GNUStepMenuImporter: Exception requesting menu update from %@: %@", clientName, e);
                            }
                        }
                    }
                }
                @catch (NSException *ex) {
                    NSDebugLog(@"GNUStepMenuImporter: Exception probing client %@: %@", clientName, ex);
                }
            }
        });
    }

    if (probesDispatched == 0) {
        NSDebugLog(@"GNUStepMenuImporter: No GNUstep menu clients discovered during scan.");
        // Do NOT reschedule automatically. Scans are triggered by window-change events
        // and registration retries, so there is no need for an unbounded polling loop.
    } else {
        NSDebugLog(@"GNUStepMenuImporter: Requested menu updates from %lu client probes", (unsigned long)probesDispatched);
    }

    NSDebugLog(@"GNUStepMenuImporter: scanForExistingMenuServices COMPLETED");
}

- (NSString *)getMenuServiceForWindow:(unsigned long)windowId
{
    return [self.clientNamesByWindow objectForKey:@(windowId)];
}

- (NSString *)getMenuObjectPathForWindow:(unsigned long)windowId
{
    (void)windowId;
    return nil;
}

- (void)setAppMenuWidget:(AppMenuWidget *)appMenuWidget
{
    _appMenuWidget = appMenuWidget;
}

#pragma mark - GNUstep Menu Server

- (oneway void)updateMenuForWindow:(bycopy NSNumber *)windowId
                          menuData:(bycopy NSDictionary *)menuData
                        clientName:(bycopy NSString *)clientName
{
    /* Early gate: no work for pushes that come too fast. */
    if (!MenuPushPasses(@"windowMenu", MenuPushWindowSource(windowId), clientName,
                        MenuPushDataKeepable(menuData) ? ^{
                            [self updateMenuForWindow:windowId menuData:menuData clientName:clientName];
                        } : nil)) {
        return;
    }

    @try {
        if (!windowId || !menuData || !clientName) return;

        /* With bycopy in the protocol, parameters should arrive as local
           objects.  If the sender (GWorkspace/Eau) was compiled with an
           older protocol, NSDictionary parameters still arrive as DO proxies.
           For proxies: materialize via plist serialization (walks the proxy
           tree once) then work with the local copy.  NSNumber and NSString
           are always sent by value by GNUstep DO regardless of bycopy. */
        NSNumber     *safeWindowId;
        NSString     *safeClientName;
        NSDictionary *safeMenuData;

        if ([(id)windowId isProxy]) {
            safeWindowId = [NSNumber numberWithUnsignedLong:
                            [windowId unsignedLongValue]];
        } else {
            safeWindowId = windowId;
        }

        if ([(id)clientName isProxy]) {
            safeClientName = [NSString stringWithString:
                              (NSString *)clientName];
        } else {
            safeClientName = clientName;
        }

        if ([(id)menuData isProxy]) {
            /* PROXY DEDUPLICATION - see the large comment block near _materializationTimeByWindow
               at the top of this file for the full explanation of why this guard exists.

               Short version: walking a proxy menu tree takes ~1 s per call; GWorkspace fires
               thousands of calls per second.  We materialize ONCE and skip all subsequent calls
               for the same window.  unregisterWindow: clears the entry when the window closes
               so the next updateMenuForWindow: call (after the window reopens) materializes fresh
               data.

               OWNERSHIP: only updateMenuForWindow: writes to _materializationTimeByWindow.
               updateMenuEnabledStatesForWindow: must never write to it (see comments there).

               Keyed by windowId AND clientName: X reuses window IDs across app relaunches, so a
               new app instance pushing for the same windowId must materialize fresh, not be
               skipped because an earlier instance already walked this window. */
            NSString *materializeKey = [NSString stringWithFormat:@"%lu:%@",
              [safeWindowId unsignedLongValue], safeClientName];
            @synchronized (_materializationTimeByWindow) {
                if (_materializationTimeByWindow[materializeKey]) {
                    NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Skipping proxy materialization for window %@ (already cached)", safeWindowId);
                    return;
                }
                _materializationTimeByWindow[materializeKey] = @YES;
            }

            /* Materialize proxy menuData by serialization. */
            /* This is the one expensive call we allow per window lifetime. */
            NSData *data = [NSPropertyListSerialization
                            dataWithPropertyList:menuData
                            format:NSPropertyListBinaryFormat_v1_0
                            options:0
                            error:NULL];
            if (data) {
                safeMenuData = [NSPropertyListSerialization
                                propertyListWithData:data
                                options:NSPropertyListImmutable
                                format:NULL
                                error:NULL];
            } else {
                NSLog(@"GNUStepMenuImporter: Failed to serialize proxy menuData for window %@", windowId);
                return;
            }
        } else {
            safeMenuData = menuData;
        }

        if (!safeWindowId || !safeMenuData || !safeClientName) return;

        /* A toolkit module sends its menu unasked, so no probe has looked it
           up, and the first use of the menu bar already has to ask it for the
           menus its program fills on use. */
        if ([[safeMenuData objectForKey:@"authoritative"] boolValue]
            && ![GNUStepMenuActionHandler existingConnectionForClient:safeClientName]) {
            MenuDOWorkerPerform(^{
                @autoreleasepool {
                    @try {
                        NSConnection *connection = [NSConnection connectionWithRegisteredName:safeClientName host:nil];
                        [GNUStepMenuActionHandler cacheConnection:connection forClient:safeClientName];
                    } @catch (NSException *e) {
                        NSLog(@"GNUStepMenuImporter: cannot look up %@: %@", safeClientName, e);
                    }
                }
            });
        }

        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Materialized menu for window %@ "
              @"(%lu top items)", safeWindowId,
              (unsigned long)[[safeMenuData objectForKey:@"items"] count]);

        NSDictionary *payload = @{ @"windowId":   safeWindowId,
                                   @"menuData":   safeMenuData,
                                   @"clientName": safeClientName };
        if ([NSThread isMainThread]) {
            [self processMenuUpdateWithPayload:payload];
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self processMenuUpdateWithPayload:payload];
            });
        }
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuImporter: Exception in updateMenuForWindow: %@", exception);
    }
}

- (void)processMenuUpdateWithPayload:(NSDictionary *)payload
{
    NSNumber *windowId = payload[@"windowId"];
    NSDictionary *menuData = payload[@"menuData"];
    NSString *clientName = payload[@"clientName"];

    // Safety: ensure this runs on main thread
    if (![NSThread isMainThread]) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: WARNING - processMenuUpdateWithPayload executing off main thread!");
    }

    /* No startup suppression or rate limit here: either would drop the
       enabled-state updates that follow an action (Copy after Select All). */
    NSDictionary *lastMenuData = [self.lastMenuDataByWindow objectForKey:windowId];
    /* Only deduplicate when the SAME client re-sends the SAME content for the
       window.  X reuses window IDs across app relaunches, so a fresh app
       instance pushing an identical menu for the same windowId must NOT be
       dropped as a duplicate - that made the global menu work only on the
       first launch of an app. */
    NSString *lastClient = [self.clientNamesByWindow objectForKey:windowId];
    if (lastClient && [lastClient isEqualToString:clientName]
        && lastMenuData && [lastMenuData isEqual:menuData]) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Skipping duplicate menu update for window %@", windowId);
        return;
    }

    unsigned long windowValue = [windowId unsignedLongValue];

    @synchronized (_authoritativeWindows()) {
        if ([[menuData objectForKey:@"authoritative"] boolValue]) {
            [_authoritativeWindows() addObject:windowId];
        } else {
            [_authoritativeWindows() removeObject:windowId];
        }
    }

    NSString *oldClient = [self.clientNamesByWindow objectForKey:windowId];
    NSMenu *oldMenu = [self.menusByWindow objectForKey:windowId];
    NSDictionary *oldData = [self.lastMenuDataByWindow objectForKey:windowId];
    BOOL structureChanged = (oldData == nil
        || ![_menuStructure(oldData) isEqual:_menuStructure(menuData)]);

    /* An update that only changes enabled/state values must keep the menu
       object the menu bar shows: the bar keeps showing the old one, so a new
       object in the cache made the next real change (Emacs swapping its
       major-mode menu) fail the "is it shown" test below.  The bar then
       stayed stale and sent actions to index paths the app no longer had. */
    BOOL keepMenu = (oldMenu && !structureChanged
                     && [oldClient isEqualToString:clientName]);
    NSMenu *menu;
    /* The kept menu is usually also the one shown; it is walked only once. */
    NSMenu *statesApplied = nil;
    if (keepMenu) {
        menu = oldMenu;
        [self applyEnabledStatesFromData:menuData toMenu:menu depth:0];
        statesApplied = menu;
    } else {
        menu = [self menuFromData:menuData
                         windowId:windowValue
                       clientName:clientName
                            path:@[]];
        GNUStepInlineInfoSubmenu(menu);
    }
    if (!menu) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Failed to build menu for window %@", windowId);
        return;
    }

    self.menusByWindow[windowId] = menu;
    self.clientNamesByWindow[windowId] = clientName;
    self.lastMenuDataByWindow[windowId] = [menuData copy];

    /* findCachedMenuForWindow: files the menu under the top-level window's ID
       as well; that copy must follow, or the menu bar keeps showing the
       window's first menu (e.g. without the items an app adds later). */
    if (oldMenu) {
        for (NSNumber *key in [self.menusByWindow allKeys]) {
            if ([self.menusByWindow objectForKey:key] == oldMenu) {
                self.menusByWindow[key] = menu;
                self.clientNamesByWindow[key] = clientName;
            }
        }
    }

    /* If the client (app instance) changed for a window that is currently
       displayed, the visible menu still carries menu items bound to the OLD
       client - a relaunched app reuses the X window ID, so those actions would
       target a dead process.  Force a reload of the displayed menu so the new
       instance's items (with the new clientName) are shown.  loadMenu:'s
       same-PID skip does not apply because the PID changed. */
    if (oldClient && ![oldClient isEqualToString:clientName]
        && self.appMenuWidget
        && self.appMenuWidget.currentWindowId == windowValue) {
        [self.appMenuWidget loadMenu:menu forWindow:windowValue];
    }

    /* Shown in the menu bar (possibly through the top-level window's ID):
       rebuild it when items were added, removed or renamed. */
    AppMenuWidget *shownIn = self.appMenuWidget;
    if (oldMenu && shownIn && shownIn.currentMenu == oldMenu) {
        if (structureChanged) {
            [shownIn showChangedMenuOfShownWindow:menu];
        } else if (shownIn.currentMenu != statesApplied) {
            [self applyEnabledStatesFromData:menuData toMenu:shownIn.currentMenu depth:0];
            statesApplied = shownIn.currentMenu;
        }
    }

    // If this window is currently displayed, apply the fresh enabled/state values
    // directly to the visible menu right now.  loadMenu:forWindow: skips rebuilds
    // when the top-level structure is unchanged (which is always true for
    // enabled-state-only changes like Copy/Paste becoming available), so without
    // this in-place update the user would never see the correct state.
    AppMenuWidget *widget = self.appMenuWidget;
    if (widget && widget.currentWindowId == windowValue && widget.currentMenu
        && widget.currentMenu != statesApplied) {
        [self applyEnabledStatesFromData:menuData toMenu:widget.currentMenu depth:0];
    }

    /* The check shows the menu of a window that has just become able to
       have one, through a full focus change that grabs every shortcut
       again.  A window whose menu is already up was brought up to date
       above, and an application pushes its menu often while it is used. */
    BOOL alreadyShown = widget && widget.currentWindowId == windowValue
                        && widget.barState.shows == MenuBarShowsWindowMenus;
    if (self.appMenuWidget && !alreadyShown) {
        NSDictionary *userInfo = @{@"windowId": windowId};
        [NSTimer scheduledTimerWithTimeInterval:0.15
                                         target:self
                                       selector:@selector(deferredMenuCheck:)
                                       userInfo:userInfo
                                        repeats:NO];
    }
}

- (oneway void)unregisterWindow:(bycopy NSNumber *)windowId
                       clientName:(bycopy NSString *)clientName
{
    @try {
        if (!windowId) return;
        NSNumber *safeId = [(id)windowId isProxy] ? [windowId copy] : windowId;
        if (!safeId) return;
        /* X reuses window IDs across app relaunches, so a late unregister
           from the instance that just quit must not remove the menu that the
           new instance has already registered for the same ID. */
        NSString *current = [self.clientNamesByWindow objectForKey:
          @([safeId unsignedLongValue])];
        if (current && clientName && ![current isEqualToString:clientName]) {
            return;
        }
        [self unregisterWindow:[safeId unsignedLongValue]];
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuImporter: Exception in unregisterWindow: %@", exception);
    }
}

#pragma mark - Application-level menus

/* Parse the pid embedded in a GNUstep menu client name
   ("io.github.gershwin-desktop.MenuClient.<pid>").  Returns 0 when unparseable. */
- (pid_t)_pidFromClientName:(NSString *)clientName
{
    if (!clientName || [clientName length] == 0) return 0;
    NSArray *parts = [clientName componentsSeparatedByString:@"."];
    NSString *pidPart = [parts lastObject];
    if (!pidPart || [pidPart length] == 0) return 0;
    return (pid_t)[pidPart integerValue];
}

/* Eau registers each app instance's menu client under this name. */
- (NSString *)_clientNameForPID:(pid_t)pid
{
    return [NSString stringWithFormat:@"%@.%d", kGershwinMenuClientNamePrefix, (int)pid];
}

/* Rewrite the _MENU_APPLICATIONS root property with the PIDs of every app
   that currently has an application-level menu.  The window manager reads
   this so its Alt-Tab switcher can list windowless apps (apps with a menu
   but no windows) alongside regular windows. */
- (void)publishMenuAppsProperty
{
    NSMutableArray *pids = [NSMutableArray array];
    NSArray *clientNames = [self.clientPidByClientName allKeys];
    for (NSString *clientName in clientNames) {
        NSNumber *pidNum = [self.clientPidByClientName objectForKey:clientName];
        if (pidNum && [pidNum unsignedIntValue] != 0) {
            [pids addObject:pidNum];
        }
    }
    /* Sort so the property is stable and diffable. */
    [pids sortUsingSelector:@selector(compare:)];
    [MenuUtils setMenuApps:pids];
}

/* Store an application-level menu for a client (removing any stale entry) and
   refresh the menu bar if that client is the currently displayed app.  The
   app is the "currently displayed app" when the widget shows an app-level
   menu (currentWindowId == 0) for the same PID. */
- (void)storeApplicationMenu:(NSMenu *)menu
                    menuData:(NSDictionary *)menuData
                  clientName:(NSString *)clientName
{
    BOOL isNew = ([self.menusByClient objectForKey:clientName] == nil);
    if (isNew) {
        /* If the same PID previously pushed under a differently-formatted name,
           drop it so we do not end up with two entries for one app. */
        pid_t pid = [self _pidFromClientName:clientName];
        for (NSString *candidate in [self.clientPidByClientName allKeys]) {
            if ([[self.clientPidByClientName objectForKey:candidate] intValue] == (int)pid
                && ![candidate isEqualToString:clientName]) {
                [self removeApplicationMenuForClient:candidate];
            }
        }
    }

    self.menusByClient[clientName] = menu;
    pid_t pid = [self _pidFromClientName:clientName];
    if (pid > 0) {
        self.clientPidByClientName[clientName] = @(pid);
    }
    self.lastApplicationMenuDataByClient[clientName] = [menuData copy];
    self.lastApplicationStateRefreshByClient[clientName] =
      @([NSDate timeIntervalSinceReferenceDate]);
    [self publishMenuAppsProperty];

    /* The menu bar decides: it reloads the menus on show, or shows those
       of the program in front that came after it. */
    [self.appMenuWidget applicationMenusDidChangeForPID:pid];
}

/* Remove an application-level menu for a client and update the menu bar if it
   was being displayed. */
- (void)removeApplicationMenuForClient:(NSString *)clientName
{
    if (!clientName) return;
    BOOL hadMenu = ([self.menusByClient objectForKey:clientName] != nil);
    [self.menusByClient removeObjectForKey:clientName];
    [self.clientPidByClientName removeObjectForKey:clientName];
    [self.lastApplicationMenuDataByClient removeObjectForKey:clientName];
    [self.lastApplicationStateRefreshByClient removeObjectForKey:clientName];

    if (!hadMenu) {
        [self publishMenuAppsProperty];
        return;
    }
    [self publishMenuAppsProperty];

    AppMenuWidget *widget = self.appMenuWidget;
    if (widget && widget.currentWindowId == 0 && widget.currentWindowPID != 0) {
        pid_t pid = [self _pidFromClientName:clientName];
        if (pid > 0 && widget.currentWindowPID == pid) {
            /* The frontmost windowless app's menu disappeared (app quit or
               unregistered).  Re-evaluate what to show. */
            dispatch_async(dispatch_get_main_queue(), ^{
                [widget updateForActiveWindow];
            });
        }
    }
}

- (oneway void)updateMenuForApplication:(bycopy NSDictionary *)menuData
                             clientName:(bycopy NSString *)clientName
{
    /* Early gate: no work for pushes that come too fast. */
    if (!MenuPushPasses(@"applicationMenu", MenuPushClientSource(clientName), clientName,
                        MenuPushDataKeepable(menuData) ? ^{
                            [self updateMenuForApplication:menuData clientName:clientName];
                        } : nil)) {
        return;
    }

    @try {
        if (!menuData || !clientName) return;

        NSString *safeClientName = [(id)clientName isProxy] ?
          [NSString stringWithString:(NSString *)clientName] : clientName;
        if (!safeClientName || [safeClientName length] == 0) return;

        NSDictionary *safeMenuData;
        if ([(id)menuData isProxy]) {
            NSData *data = [NSPropertyListSerialization
                            dataWithPropertyList:menuData
                            format:NSPropertyListBinaryFormat_v1_0
                            options:0
                            error:NULL];
            if (!data) {
                NSLog(@"GNUStepMenuImporter: Failed to serialize proxy app menuData for %@", clientName);
                return;
            }
            safeMenuData = [NSPropertyListSerialization
                            propertyListWithData:data
                            options:NSPropertyListImmutable
                            format:NULL
                            error:NULL];
        } else {
            safeMenuData = menuData;
        }
        if (!safeMenuData) return;

        NSDictionary *payload = @{ @"menuData": safeMenuData,
                                   @"clientName": safeClientName };
        if ([NSThread isMainThread]) {
            [self processApplicationMenuUpdateWithPayload:payload];
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self processApplicationMenuUpdateWithPayload:payload];
            });
        }
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuImporter: Exception in updateMenuForApplication: %@", exception);
    }
}

- (void)processApplicationMenuUpdateWithPayload:(NSDictionary *)payload
{
    NSDictionary *menuData = payload[@"menuData"];
    NSString *clientName = payload[@"clientName"];

    NSDictionary *lastMenuData = [self.lastApplicationMenuDataByClient objectForKey:clientName];
    if (lastMenuData && [lastMenuData isEqual:menuData]) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Skipping duplicate app menu for %@", clientName);
        return;
    }

    NSMenu *menu = [self menuFromData:menuData
                             windowId:0
                           clientName:clientName
                                path:@[]];
    if (!menu) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: Failed to build app menu for %@", clientName);
        return;
    }
    GNUStepInlineInfoSubmenu(menu);
    [self storeApplicationMenu:menu menuData:menuData clientName:clientName];
}

- (oneway void)unregisterApplication:(bycopy NSString *)clientName
{
    @try {
        if (!clientName) return;
        NSString *safeClientName = [(id)clientName isProxy] ?
          [NSString stringWithString:(NSString *)clientName] : clientName;
        if (!safeClientName) return;
        [self removeApplicationMenuForClient:safeClientName];
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuImporter: Exception in unregisterApplication: %@", exception);
    }
}

- (oneway void)updateApplicationMenuEnabledStates:(bycopy NSDictionary *)menuData
                                        clientName:(bycopy NSString *)clientName
{
    /* Early gate: as for the window-level state path. */
    if (!MenuPushPasses(@"applicationState", MenuPushClientSource(clientName), clientName,
                        MenuPushDataKeepable(menuData) ? ^{
                            [self updateApplicationMenuEnabledStates:menuData clientName:clientName];
                        } : nil)) {
        return;
    }

    @try {
        if (!menuData || !clientName) return;
        NSString *safeClientName = [(id)clientName isProxy] ?
          [NSString stringWithString:(NSString *)clientName] : clientName;
        if (!safeClientName) return;

        NSDictionary *safeMenuData;
        if ([(id)menuData isProxy]) {
            NSData *data = [NSPropertyListSerialization
                            dataWithPropertyList:menuData
                            format:NSPropertyListBinaryFormat_v1_0
                            options:0
                            error:NULL];
            if (!data) return;
            safeMenuData = [NSPropertyListSerialization
                            propertyListWithData:data
                            options:NSPropertyListImmutable
                            format:NULL
                            error:NULL];
        } else {
            safeMenuData = menuData;
        }
        if (!safeMenuData) return;

        dispatch_async(dispatch_get_main_queue(), ^{
            NSMenu *menu = [self.menusByClient objectForKey:safeClientName];
            if (menu) {
                [self applyEnabledStatesFromData:safeMenuData toMenu:menu depth:0];
                self.lastApplicationStateRefreshByClient[safeClientName] =
                  @([NSDate timeIntervalSinceReferenceDate]);
                /* Mirror to the visible menu if this app is currently shown. */
                AppMenuWidget *widget = self.appMenuWidget;
                if (widget && widget.currentWindowId == 0 && widget.currentMenu
                    && widget.currentWindowPID != 0
                    && widget.currentWindowPID == [self _pidFromClientName:safeClientName]) {
                    [self applyEnabledStatesFromData:safeMenuData
                                              toMenu:widget.currentMenu
                                               depth:0];
                }
            }
        });
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuImporter: Exception in updateApplicationMenuEnabledStates: %@", exception);
    }
}

- (oneway void)blinkMenuTitle:(bycopy NSString *)title
                   clientName:(bycopy NSString *)clientName
{
    @try {
        if (!title || !clientName) return;
        NSString *safeTitle = [NSString stringWithString:(NSString *)title];
        NSString *safeClientName = [NSString stringWithString:(NSString *)clientName];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.appMenuWidget blinkTitle:safeTitle
                                    forPID:[self _pidFromClientName:safeClientName]];
        });
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuImporter: Exception in blinkMenuTitle: %@", exception);
    }
}

/* Ask a client to re-push its application-level menu (startup recovery when
   Menu.app started after a windowless app).  Uses only cached connections so
   the main thread never blocks on a DO name lookup. */
- (void)requestApplicationMenuUpdateForClient:(NSString *)clientName
{
    if (!clientName) return;
    NSConnection *connection = [GNUStepMenuActionHandler existingConnectionForClient:clientName];
    if (connection && [connection isValid]) {
        @try {
            id proxy = [connection rootProxy];
            if (proxy) {
                [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
                [(id)proxy requestApplicationMenuUpdate];
            }
        } @catch (NSException *e) {
            NSDebugLog(@"GNUStepMenuImporter: Exception requesting app menu update from %@: %@", clientName, e);
        }
    }
}

/* MenuProtocolHandler / unified API for app-level menus. */

- (NSArray *)applicationMenuPIDs
{
    NSMutableArray *pids = [NSMutableArray array];
    for (NSString *clientName in [self.clientPidByClientName allKeys]) {
        if ([self.menusByClient objectForKey:clientName]) {
            [pids addObject:[self.clientPidByClientName objectForKey:clientName]];
        }
    }
    return pids;
}

- (BOOL)hasApplicationMenuForPID:(pid_t)pid
{
    if (pid <= 0) return NO;
    for (NSString *clientName in [self.clientPidByClientName allKeys]) {
        if ([[self.clientPidByClientName objectForKey:clientName] intValue] == (int)pid
            && [self.menusByClient objectForKey:clientName]) {
            return YES;
        }
    }
    return NO;
}

- (NSMenu *)getApplicationMenuForPID:(pid_t)pid
{
    if (pid <= 0) return nil;
    for (NSString *clientName in [self.clientPidByClientName allKeys]) {
        if ([[self.clientPidByClientName objectForKey:clientName] intValue] == (int)pid) {
            /* A program that crashed never unregisters; asked now, when its
               menus would be shown, rather than at the next sweep, so the
               bar does not show a dead program's menus meanwhile.  The menus
               are dropped after this call, not inside it: the caller is in
               the middle of deciding what the bar shows. */
            if (!MenuProcessIsAlive(pid)) {
                [self performSelector:@selector(reconcileApplicationMenusWithLiveProcesses)
                           withObject:nil
                           afterDelay:0];
                return nil;
            }
            return [self.menusByClient objectForKey:clientName];
        }
    }
    return nil;
}

- (BOOL)refreshApplicationMenuStateForPID:(pid_t)pid
{
    if (pid <= 0) return NO;
    for (NSString *clientName in [self.clientPidByClientName allKeys]) {
        if ([[self.clientPidByClientName objectForKey:clientName] intValue] != (int)pid) {
            continue;
        }
        NSMenu *menu = [self.menusByClient objectForKey:clientName];
        if (!menu) return NO;
        NSNumber *last = [self.lastApplicationStateRefreshByClient objectForKey:clientName];
        if (last && ([NSDate timeIntervalSinceReferenceDate] - [last doubleValue]) < 2.0) {
            return YES; /* states known current within TTL */
        }
        /* No cached connection means nothing fresh to pull; the client's own
           pushes keep states current for windowless apps. */
        NSConnection *connection = [GNUStepMenuActionHandler existingConnectionForClient:clientName];
        if (connection && [connection isValid]) {
            @try {
                id proxy = [connection rootProxy];
                if (proxy) {
                    [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
                    id flat = [(id)proxy validateMenuStateForWindow:@(0)];
                    if ([flat isKindOfClass:[NSArray class]]) {
                        [self applyEnabledStatesFromFlatArray:flat toMenu:menu];
                        self.lastApplicationStateRefreshByClient[clientName] =
                          @([NSDate timeIntervalSinceReferenceDate]);
                        return YES;
                    }
                }
            } @catch (NSException *e) {
                NSDebugLog(@"GNUStepMenuImporter: Exception refreshing app menu state for %@: %@", clientName, e);
            }
        }
        return NO;
    }
    return NO;
}

#pragma mark - Menu State Refresh

// Walk a serialized menu data tree and apply fresh enabled/state values to the
// corresponding items in an existing NSMenu.  Items are matched by title so that
// Menu.app-only items (e.g. the ⌘ system item inserted by setupMenuViewWithMenu:)
// are simply skipped - they are absent from the fresh serialized data.
// This modifies items in-place and does NOT rebuild the menu, preserving all
// action/target/representedObject wiring.
- (void)applyEnabledStatesFromData:(NSDictionary *)menuData
                            toMenu:(NSMenu *)menu
                             depth:(NSUInteger)depth
{
    if (!menuData || !menu || depth > 64) {
        return;
    }

    NSArray *itemsData = [menuData objectForKey:@"items"];
    if (![itemsData isKindOfClass:[NSArray class]]) {
        return;
    }

    NSArray *existingItems = [menu itemArray];

    for (id rawItemData in itemsData) {
        if (![rawItemData isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSDictionary *itemData = (NSDictionary *)rawItemData;

        // Separators carry no enabled/state information.
        NSNumber *isSeparatorData = [itemData objectForKey:@"isSeparator"];
        if ([isSeparatorData boolValue]) {
            continue;
        }

        NSString *dataTitle = [itemData objectForKey:@"title"];
        if (![dataTitle isKindOfClass:[NSString class]] || [dataTitle length] == 0) {
            continue;
        }

        // Find the matching NSMenuItem by title.  Menu.app-only items (⌘, etc.)
        // are not present in the serialized data and will simply not be matched.
        // A Quit moved into the application menu (GIMP's) is found under the
        // title the program gave it, not the "Quit <Program>" it shows.
        NSMenuItem *matchedItem = MenuQuitItemWithProgramTitle(menu, dataTitle,
            [[MenuQuitController sharedController] takenQuit]);

        if (!matchedItem) {
            /* The items of Info stand in the application menu itself
               (MenuInlineInfoSubmenu). */
            NSDictionary *infoData = [itemData objectForKey:@"submenu"];
            if (depth == 1 && [dataTitle isEqualToString:@"Info"]
                && [infoData isKindOfClass:[NSDictionary class]]) {
                [self applyEnabledStatesFromData:infoData toMenu:menu depth:depth + 1];
            }
            /* Items the program left in its bar were gathered into the
               application menu (MenuGatherApplicationMenu). */
            NSMenuItem *first = [existingItems firstObject];
            if (depth == 0 && [first hasSubmenu]) {
                [self applyEnabledStatesFromData:@{ @"items": @[itemData] }
                                          toMenu:[first submenu]
                                           depth:1];
            }
            continue;
        }

        // Apply enabled and state.
        NSNumber *enabled = [itemData objectForKey:@"enabled"];
        if ([enabled isKindOfClass:[NSNumber class]]) {
            [matchedItem setEnabled:[enabled boolValue]];
        }
        NSNumber *state = [itemData objectForKey:@"state"];
        if ([state isKindOfClass:[NSNumber class]]) {
            [matchedItem setState:[state integerValue]];
        }

        // Recurse into submenus.
        NSDictionary *submenuData = [itemData objectForKey:@"submenu"];
        if ([submenuData isKindOfClass:[NSDictionary class]] && [matchedItem hasSubmenu]) {
            [self applyEnabledStatesFromData:submenuData
                                      toMenu:[matchedItem submenu]
                                       depth:depth + 1];
        }
    }
}

// Apply enabled/state from a flat array of @[title, enabled, state] triples.
// Matches by title so the ⌘ system item at Menu.app index 0 is handled correctly.
- (void)applyEnabledStatesFromFlatArray:(NSArray *)flatArray
                                 toMenu:(NSMenu *)menu
{
    if (!flatArray || !menu) return;
    // Build title -> entry map for fast lookup
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    for (id entry in flatArray) {
        if (![entry isKindOfClass:[NSArray class]] || [entry count] < 3) continue;
        NSString *title = [entry objectAtIndex:0];
        if ([title isKindOfClass:[NSString class]] && [title length] > 0) {
            map[title] = entry;
        }
    }
    // Walk menu tree by title, applying enabled/state
    [self _applyFlatArrayMap:map toMenu:menu];
}

- (void)_applyFlatArrayMap:(NSDictionary *)map toMenu:(NSMenu *)menu
{
    /* The program reports a Quit moved into the application menu under its
       own title, not the "Quit <Program>" it shows there. */
    NSArray *takenQuit = [[MenuQuitController sharedController] takenQuit];
    for (NSMenuItem *item in [menu itemArray]) {
        if ([item isSeparatorItem]) continue;
        NSString *title = MenuQuitProgramTitleOfItem(item, takenQuit);
        if (!title || [title length] == 0) continue;
        NSArray *entry = map[title];
        if (entry && [entry count] >= 3) {
            NSNumber *enabled = [entry objectAtIndex:1];
            if ([enabled isKindOfClass:[NSNumber class]]) {
                [item setEnabled:[enabled boolValue]];
            }
            NSNumber *state = [entry objectAtIndex:2];
            if ([state isKindOfClass:[NSNumber class]]) {
                [item setState:[state integerValue]];
            }
        }
        if ([item hasSubmenu]) {
            [self _applyFlatArrayMap:map toMenu:[item submenu]];
        }
    }
}

/* Clients that returned menu data from refreshedMenuDataForWindow:, and
   clients that turned out not to implement it.  Guarded by @synchronized. */
static NSMutableSet *_clientsWithDynamicMenus(void)
{
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [[NSMutableSet alloc] init]; });
    return set;
}

static NSMutableSet *_clientsWithoutDynamicMenuSupport(void)
{
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [[NSMutableSet alloc] init]; });
    return set;
}

/* Asks a client whose submenus are filled when they are used (GTK programs)
   to fill them again, and puts any change into the menu in place.  Runs when
   the user starts using the menu bar, before a dropdown exists, so the items
   can be exchanged without disturbing a menu that is being tracked. */
- (void)refreshDynamicMenusViaProxy:(id)proxy
                          forWindow:(unsigned long)windowId
                         clientName:(NSString *)clientName
{
    if (clientName == nil) return;
    @synchronized (self) {
        if ([_clientsWithoutDynamicMenuSupport() containsObject:clientName]) return;
    }

    id result = nil;
    @try {
        result = [(id<GSGNUstepMenuClient>)proxy refreshedMenuDataForWindow:@(windowId)];
        if (result && [result isProxy]) {
            NSData *plist = [NSPropertyListSerialization dataWithPropertyList:result
                                                                       format:NSPropertyListBinaryFormat_v1_0
                                                                      options:0
                                                                        error:NULL];
            result = plist ? [NSPropertyListSerialization propertyListWithData:plist
                                                                       options:NSPropertyListImmutable
                                                                        format:NULL
                                                                         error:NULL] : nil;
        }
    } @catch (NSException *e) {
        /* A timeout says nothing about support; only a client that does not
           know the method is left alone from now on. */
        if ([[e name] isEqualToString:NSInvalidArgumentException]) {
            @synchronized (self) {
                [_clientsWithoutDynamicMenuSupport() addObject:clientName];
            }
        }
        return;
    }

    @synchronized (self) {
        if (result == nil) {
            [_clientsWithDynamicMenus() removeObject:clientName];
        } else {
            [_clientsWithDynamicMenus() addObject:clientName];
        }
    }
    if ([result isKindOfClass:[NSDictionary class]] && [(NSDictionary *)result count] > 0) {
        [self applyRefreshedMenuData:result forWindow:windowId clientName:clientName];
    }
}

/* Exchanges the items of the submenus whose structure differs from the menu
   shown, keeping the NSMenu objects (and the menu bar's items) in place. */
- (void)applyRefreshedMenuData:(NSDictionary *)data
                     forWindow:(unsigned long)windowId
                    clientName:(NSString *)clientName
{
    NSNumber *key = @(windowId);
    NSDictionary *fresh = data;
    NSDictionary *old = [self.lastMenuDataByWindow objectForKey:key];
    NSMenu *menu = [self.menusByWindow objectForKey:key];
    NSArray *oldItems = [old objectForKey:@"items"];
    NSArray *newItems = [fresh objectForKey:@"items"];
    if (!menu || !oldItems || [oldItems count] != [newItems count]) {
        /* Top-level items came or went: a full rebuild is the only way. */
        NSDictionary *payload = @{ @"windowId": key, @"menuData": fresh, @"clientName": clientName };
        [self processMenuUpdateWithPayload:payload];
        return;
    }

    NSMenu *shown = (self.appMenuWidget && self.appMenuWidget.currentWindowId == windowId)
                    ? self.appMenuWidget.currentMenu : nil;
    for (NSUInteger i = 0; i < [newItems count]; i++) {
        NSDictionary *oldSub = [[oldItems objectAtIndex:i] objectForKey:@"submenu"];
        NSDictionary *newSub = [[newItems objectAtIndex:i] objectForKey:@"submenu"];
        if (!newSub || [_menuStructure(oldSub ?: @{}) isEqual:_menuStructure(newSub)]) continue;

        NSString *title = [[newItems objectAtIndex:i] objectForKey:@"title"];
        for (NSMenu *candidate in @[menu, shown ?: (id)[NSNull null]]) {
            if (![candidate isKindOfClass:[NSMenu class]]) continue;
            /* Matched by title: Menu.app adds items of its own at the front. */
            for (NSMenuItem *item in [candidate itemArray]) {
                if (![[item title] isEqualToString:title] || ![item hasSubmenu]) continue;
                NSMenu *target = [item submenu];
                /* Built per target: an item can belong to one menu only. */
                NSMenu *built = [self menuFromData:newSub
                                          windowId:windowId
                                        clientName:clientName
                                              path:@[@(i)]];
                /* A menu remembers the submenu that was open last, without
                   owning it, to show it again.  Closing that submenu makes the
                   menu forget it before it goes away with its item. */
                [[target attachedMenu] close];
                while ([target numberOfItems] > 0) [target removeItemAtIndex:0];
                for (NSMenuItem *moved in [[built itemArray] copy]) {
                    [built removeItem:moved];
                    [target addItem:moved];
                }
                if (i == 0) {
                    MenuInlineInfoSubmenu(target, title);
                }
                /* A Quit moved to the application menu stays there. */
                [[MenuQuitController sharedController] menuWasRefilled:target];
                break;
            }
        }
    }
    self.lastMenuDataByWindow[key] = [fresh copy];
}

/* Called when this window's menu comes to the front, after the grabs of the
   previous application were released. */
/* The client a menu built by -menuFromData:... came from. */
static NSString *GNUStepClientNameOfMenu(NSMenu *menu)
{
    for (NSMenuItem *item in [menu itemArray]) {
        NSDictionary *info = [item representedObject];
        if ([info isKindOfClass:[NSDictionary class]]
            && [[info objectForKey:@"clientName"] length] > 0) {
            return [info objectForKey:@"clientName"];
        }
        NSString *name = [item submenu] ? GNUStepClientNameOfMenu([item submenu]) : nil;
        if (name) return name;
    }
    return nil;
}

/* Whether the application that sent clientName's menu has the keyboard.
   A GNUstep application handles its own shortcuts in its key window; one
   without a window (shown in the bar through its application menu) gets no
   key presses at all, so Menu has to take its shortcuts. */
- (BOOL)clientOwnsKeyboardFocus:(NSString *)clientName
{
    Display *display = [MenuUtils sharedDisplay];
    pid_t pid = [self _pidFromClientName:clientName];
    Window focus = None;
    int revert = 0;

    if (!display || pid <= 0) return NO;
    XGetInputFocus(display, &focus, &revert);
    if (focus == None || focus == PointerRoot) return NO;
    return [MenuUtils getWindowPID:focus] == pid;
}

- (void)reregisterShortcutsForMenu:(NSMenu *)menu windowId:(unsigned long)windowId
{
    /* The application menu of an application that does not have the
       keyboard: every shortcut in it goes through Menu. */
    NSString *clientName = (windowId == 0) ? GNUStepClientNameOfMenu(menu) : nil;
    BOOL takeAll = clientName && ![self clientOwnsKeyboardFocus:clientName];
    /* As AppKit does, a key combination belongs to the first enabled item
       that has it (Terminal's Shell menu has Cmd-N on New and on the
       disabled Run Command...). */
    NSMutableSet *taken = [NSMutableSet set];
    for (NSMenuItem *item in MenuItemsWithShortcutsHandledBy([menu itemArray], [GNUStepMenuActionHandler class])) {
        NSDictionary *info = [item representedObject];
        if (![info isKindOfClass:[NSDictionary class]]
            || (!takeAll && ![[info objectForKey:@"shortcutViaMenu"] boolValue])) {
            continue;
        }
        if (![DBusMenuShortcutParser shouldRegisterGlobalShortcutForKey:[item keyEquivalent]
                                                             modifiers:[item keyEquivalentModifierMask]]) {
            continue;
        }
        if (takeAll) {
            NSString *combination = [NSString stringWithFormat:@"%@|%lu", [item keyEquivalent],
                                     (unsigned long)[item keyEquivalentModifierMask]];
            if (![item isEnabled] || [taken containsObject:combination]) {
                continue;
            }
            [taken addObject:combination];
        }
        GNUStepShortcutTarget *target = [[GNUStepShortcutTarget alloc] initWithTitle:[item title] info:info];
        NSString *identifier = [NSString stringWithFormat:@"%@_%@", [info objectForKey:@"windowId"],
                                [[info objectForKey:@"indexPath"] componentsJoinedByString:@"."]];
        [[X11ShortcutManager sharedManager] registerAppShortcutForMenuItem:item
                                                                    target:target
                                                                    action:@selector(fire:)
                                                                identifier:identifier];
    }
}

- (BOOL)refreshMenuStateForWindow:(unsigned long)windowId
{
    NSNumber *key = @(windowId);
    NSString *clientName = [self.clientNamesByWindow objectForKey:key];
    if (!clientName) {
        NSLog(@"GNUStepMenuImporter: refreshMenuStateForWindow[%lu]: no client in cache (keys=%@)", windowId, [self.clientNamesByWindow allKeys]);
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: refreshMenuStateForWindow: no client for window %lu", windowId);
        return NO;
    }

    NSMenu *menu = [self.menusByWindow objectForKey:key];
    if (!menu) {
        NSLog(@"GNUStepMenuImporter: refreshMenuStateForWindow[%lu]: no menu in cache (keys=%@)", windowId, [self.menusByWindow allKeys]);
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: refreshMenuStateForWindow: no menu for window %lu", windowId);
        return NO;
    }

    /* Make a lightweight DO call to get fresh enabled/state values.
       validateMenuStateForWindow: now returns a flat NSArray of
       @[title, enabled, state] triples - no nested dictionaries, so
       it copies over DO in a single batch instantly regardless of
       bycopy support.  We match items by TITLE to handle the ⌘
       system item at index 0. */
    id rawResult = nil;

    /* Only use a connection that is ALREADY cached.  Doing the DO name lookup
       here (connectionWithRegisteredName:) on the main thread would block the
       whole menu bar while a stalled client (e.g. Workspace) resolves.  The
       background probes cache connections when they succeed, so a healthy
       client is found here; an uncached client means we have nothing fresh to
       offer, so fall through to the stale-state path instead of blocking. */
    NSConnection *connection = [GNUStepMenuActionHandler existingConnectionForClient:clientName];
    if (connection && [connection isValid]) {
        /* -rootProxy waits on the REPLY timeout, not the request timeout
           (it has no request of its own to bound yet) - GNUstep defaults
           that to 1.0E12s, effectively forever.  A cached connection whose
           peer died without invalidating it (isValid still YES) would
           otherwise wedge the whole menu bar here indefinitely. */
        [connection setRequestTimeout:0.3];
        [connection setReplyTimeout:0.3];
        id proxy = [connection rootProxy];
        if (proxy) {
            [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
            /* First: what fills a menu on use sets its items' states too. */
            [self refreshDynamicMenusViaProxy:proxy forWindow:windowId clientName:clientName];
            @try {
                rawResult = [(id<GSGNUstepMenuClient>)proxy validateMenuStateForWindow:@(windowId)];
                /* Materialize proxy in one batch via plist if needed */
                if (rawResult && [(id)rawResult isProxy]) {
                    @try {
                        NSError *err = nil;
                        NSData *plist = [NSPropertyListSerialization dataWithPropertyList:rawResult format:NSPropertyListBinaryFormat_v1_0 options:0 error:&err];
                        if (plist && !err) {
                            rawResult = [NSPropertyListSerialization propertyListWithData:plist options:NSPropertyListImmutable format:nil error:&err];
                        }
                    } @catch (NSException *e) {}
                    if (!rawResult) rawResult = [rawResult copy];
                }
            } @catch (NSException *e) {}
        }
    }

    NSMenu *safeMenu = [self.menusByWindow objectForKey:@(windowId)];
    if (!safeMenu) safeMenu = menu;

    if ([rawResult isKindOfClass:[NSArray class]]) {
        [self applyEnabledStatesFromFlatArray:rawResult toMenu:safeMenu];
        AppMenuWidget *widget = self.appMenuWidget;
        if (widget && widget.currentWindowId == windowId && widget.currentMenu != nil && widget.currentMenu != safeMenu) {
            [self applyEnabledStatesFromFlatArray:rawResult toMenu:widget.currentMenu];
        }
    } else {
        [safeMenu update];
    }

    /* Mark states as freshly refreshed so repeated menu opens skip the
       synchronous DO pull for STATE_REFRESH_TTL seconds. */
    @synchronized (self) {
        self.lastStateRefreshByWindow[@(windowId)] = @([NSDate timeIntervalSinceReferenceDate]);
    }
    return YES;
}

- (void)noteMenuBarTrackingForWindow:(unsigned long)windowId pid:(pid_t)pid
{
    NSString *clientName = nil;
    if (windowId != 0) {
        clientName = [self.clientNamesByWindow objectForKey:@(windowId)];
    } else if (pid > 0) {
        clientName = [self _clientNameForPID:pid];
    }
    if (!clientName) return;

    if ([GNUStepMenuActionHandler existingConnectionForClient:clientName]) {
        [self _sendMenuBarTrackingToClient:@[clientName]];
        return;
    }
    /* No probe has cached this client yet, or its port went stale.  Look up
       only the port off the main thread, so the press never waits on the
       name server.  Only the port: the main thread makes its own
       connection from it, on its own receive port. */
    MenuDOWorkerPerform(^{
        @autoreleasepool {
            NSPort *port = nil;
            @try {
                port = [[NSPortNameServer systemDefaultPortNameServer] portForName:clientName];
            } @catch (NSException *e) {
                port = nil;
            }
            if (!port) return;
            /* Not dispatch_get_main_queue(), which GNUstep's run loop does
               not drain while Menu idles, and in the tracking mode too: the
               press usually starts menu tracking, which would hold the send
               until the menu closes. */
            [self performSelectorOnMainThread:@selector(_sendMenuBarTrackingToClient:)
                                   withObject:@[clientName, port]
                                waitUntilDone:NO
                                        modes:@[NSDefaultRunLoopMode, NSEventTrackingRunLoopMode]];
        }
    });
}

/* clientAndPort: the client name, and the port looked up for it when the
   cache had none. */
- (void)_sendMenuBarTrackingToClient:(NSArray *)clientAndPort
{
    NSString *clientName = clientAndPort[0];
    NSConnection *connection = [GNUStepMenuActionHandler existingConnectionForClient:clientName];
    if (!connection && [clientAndPort count] > 1) {
        NSPort *receivePort = [[NSConnection defaultConnection] receivePort];
        NSPort *sendPort = clientAndPort[1];
        if ([receivePort isMemberOfClass:[sendPort class]]) {
            connection = [NSConnection connectionWithReceivePort:receivePort sendPort:sendPort];
            [GNUStepMenuActionHandler cacheConnection:connection forClient:clientName];
        }
    }
    if (!connection || ![connection isValid]) return;
    [connection setRequestTimeout:0.3];
    [connection setReplyTimeout:0.3];
    @try {
        id proxy = [connection rootProxy];
        /* The protocol gives the proxy the oneway signature locally, so the
           send costs no method-signature round trip and never waits for a
           reply, even from a client that does not know the method. */
        [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
        [(id<GSGNUstepMenuClient>)proxy menuBarDidBeginTracking];
    } @catch (NSException *e) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: menuBarDidBeginTracking to %@ failed: %@", clientName, e);
    }
}

/* Returns YES when the enabled/checkmark states for the window are known to be
   current, i.e. they were pulled or pushed within the given TTL.  Windows we do
   not track (GTK/DBus menus, which have no state-pull path) are reported as
   fresh so the caller skips the useless pull. */
- (BOOL)menuStatesAreFreshForWindow:(unsigned long)windowId
                          withinTTL:(NSTimeInterval)ttl
{
    NSNumber *key = @(windowId);
    NSMenu *menu = nil;
    @synchronized (self) {
        menu = [self.menusByWindow objectForKey:key];
        /* Submenus the client rebuilds when they are used are never fresh. */
        if (menu && [_clientsWithDynamicMenus() containsObject:[self.clientNamesByWindow objectForKey:key]]) {
            return NO;
        }
        if (menu) {
            NSNumber *ts = [self.lastStateRefreshByWindow objectForKey:key];
            if (!ts) return NO;
            NSTimeInterval age = [NSDate timeIntervalSinceReferenceDate] - [ts doubleValue];
            return (age < ttl);
        }
    }
    /* No tracked menu for this window - nothing for us to refresh. */
    return YES;
}

// Lightweight oneway push from Eau: applies only enabled/state in-place on the
// existing NSMenu without rebuilding it.
// This is the fast path called immediately after every menu action fires in Eau.
- (oneway void)updateMenuEnabledStatesForWindow:(bycopy NSNumber *)windowId
                                       menuData:(bycopy NSDictionary *)menuData
                                     clientName:(bycopy NSString *)clientName
{
    /* No logging before the throttle gate: GWorkspace fires this path
       thousands of times per second, and an unconditional NSLog here burned
       CPU on string formatting + log I/O for every dropped call. */
    /* Throttle to 50 ms: GWorkspace fires this path thousands of times per second.
       50 ms is imperceptible to the user but cuts CPU by ~98%.  Enabled-state
       changes (Copy/Paste becoming available after text selection) are visible to
       the user within one 50 ms window, which is indistinguishable from instant.
       The on-demand pull path (menuWillOpen: → refreshMenuStateForWindow:) ensures
       states are always fresh by the time the user actually opens a submenu. */
    if (!MenuPushPasses(@"windowState", MenuPushWindowSource(windowId), clientName,
                        MenuPushDataKeepable(menuData) ? ^{
                            [self updateMenuEnabledStatesForWindow:windowId
                                                          menuData:menuData
                                                        clientName:clientName];
                        } : nil)) {
        return;
    }

    NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: updateMenuEnabledStatesForWindow accepted - windowId=%@", windowId);

    (void)clientName;
    // Validate parameters - we're on a background DO thread.
    if (![windowId isKindOfClass:[NSNumber class]] ||
        ![menuData isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSNumber *safeId = [windowId copy];

    /* PROXY HANDLING FOR STATE UPDATES
       ----------------------------------
       'menuData' may arrive as a DO proxy when the sender was compiled without
       the bycopy protocol qualifier.  We must materialize it to access its
       enabled/state values.

       *** CRITICAL: DO NOT WRITE TO _materializationTimeByWindow HERE. ***

       _materializationTimeByWindow is exclusively owned by updateMenuForWindow:.
       Its purpose is to deduplicate expensive full-menu proxy walks during the
       window-switch flood (thousands of calls/second for the same window).

       If a state-update call arrives BEFORE the full menu update - which happens
       regularly with Chrome, Chromium, and any fast-starting app - writing to
       _materializationTimeByWindow here would cause updateMenuForWindow: to see
       the window as "already cached" and skip its proxy walk entirely.  The
       window would never get an entry in menusByWindow, and the app menu would
       never appear.

       Why materializing here is safe despite cost:
       - The 50 ms throttle gate above limits us to at most 20 calls/second.
       - updateMenuEnabledStatesForWindow: is only sent when menu states actually
         change (user makes a selection, edits text, etc.) - far fewer calls than
         the focus-change flood that hits updateMenuForWindow:.
       - Outside of window-switch floods the DO channel is quiet, so proxy walks
         complete in < 50 ms rather than the ~1 s seen under heavy congestion.

       DO NOT replace this materialization with lastMenuDataByWindow lookup.
       lastMenuDataByWindow holds the state at the time the full menu was first
       built (e.g., Copy=disabled).  Using it for state updates actively overwrites
       fresh states (e.g., Copy=enabled after Select All) and breaks copy/paste. */
    NSDictionary *safeData = nil;
    if ([(id)menuData isProxy]) {
        /* Materialize proxy: one batch IPC walk, result stored locally. */
        @try {
            NSError *err = nil;
            NSData *plist = [NSPropertyListSerialization dataWithPropertyList:menuData
                                                                        format:NSPropertyListBinaryFormat_v1_0
                                                                       options:0
                                                                         error:&err];
            if (plist && !err) {
                safeData = [NSPropertyListSerialization propertyListWithData:plist
                                                                      options:NSPropertyListImmutable
                                                                       format:nil
                                                                        error:&err];
            }
        } @catch (NSException *e) { /* fall through to copy below */ }
        if (!safeData) safeData = [menuData copy];
    } else {
        /* Non-proxy (bycopy arrived as local copy) - use directly, no expensive walk. */
        safeData = menuData;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        NSMenu *menu = [self.menusByWindow objectForKey:safeId];
        if (!menu) {
            NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: updateMenuEnabledStatesForWindow: no menu for window %@", safeId);
            return;
        }
        [self applyEnabledStatesFromData:safeData toMenu:menu depth:0];
        // Also apply to the currently displayed menu if it is a different object.
        // processMenuUpdateWithPayload: can rebuild the cached menu, making
        // menusByWindow[windowId] diverge from appMenuWidget.currentMenu until the
        // 150 ms deferred-check fires.  Updating both here ensures the visible menu
        // reflects the latest enabled/state values immediately.
        AppMenuWidget *widget = self.appMenuWidget;
        if (widget &&
            widget.currentWindowId == [safeId unsignedLongValue] &&
            widget.currentMenu != nil &&
            widget.currentMenu != menu) {
            [self applyEnabledStatesFromData:safeData toMenu:widget.currentMenu depth:0];
        }
        @synchronized (self) {
            self.lastStateRefreshByWindow[safeId] = @([NSDate timeIntervalSinceReferenceDate]);
        }
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: updateMenuEnabledStatesForWindow: applied states for window %@", safeId);
    });
}

#pragma mark - Menu Construction

- (NSMenu *)menuFromData:(NSDictionary *)menuData
                windowId:(unsigned long)windowId
              clientName:(NSString *)clientName
                   path:(NSArray *)path
{
    // Defensive checks: limit recursion depth to avoid stack overflows and avoid bad types
    const NSUInteger MAX_DEPTH = 64;
    if ([path count] > MAX_DEPTH) {
        NSDebugLLog(@"gwcomp", @"GNUStepMenuImporter: menuFromData exceeded max depth (%lu) for window %lu", (unsigned long)MAX_DEPTH, windowId);
        return nil;
    }

    NSString *title = @"";
    id rawTitle = [menuData objectForKey:@"title"];
    if ([rawTitle isKindOfClass:[NSString class]]) {
        title = rawTitle;
    }

    NSArray *itemsData = [menuData objectForKey:@"items"];
    if (![itemsData isKindOfClass:[NSArray class]]) {
        itemsData = @[];
    }

    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    [menu setAutoenablesItems:NO];

    for (NSUInteger i = 0; i < [itemsData count]; i++) {
        id itemObj = [itemsData objectAtIndex:i];
        if (![itemObj isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSDictionary *itemData = (NSDictionary *)itemObj;

        NSNumber *isSeparator = [itemData objectForKey:@"isSeparator"];
        if ([isSeparator boolValue]) {
            [menu addItem:[NSMenuItem separatorItem]];
            continue;
        }

        NSString *itemTitle = @"";
        id rawItemTitle = [itemData objectForKey:@"title"];
        if ([rawItemTitle isKindOfClass:[NSString class]]) {
            itemTitle = rawItemTitle;
        }
        NSString *keyEquivalent = @"";
        id rawKey = [itemData objectForKey:@"keyEquivalent"];
        if ([rawKey isKindOfClass:[NSString class]]) {
            keyEquivalent = rawKey;
        }

        NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:itemTitle
                                                         action:nil
                                                  keyEquivalent:keyEquivalent];

        NSNumber *enabled = [itemData objectForKey:@"enabled"];
        NSNumber *state = [itemData objectForKey:@"state"];
        NSNumber *modifierMask = [itemData objectForKey:@"keyEquivalentModifierMask"];

        if ([enabled isKindOfClass:[NSNumber class]]) {
            [menuItem setEnabled:[enabled boolValue]];
        }
        if ([state isKindOfClass:[NSNumber class]]) {
            [menuItem setState:[state integerValue]];
        }
        if ([modifierMask isKindOfClass:[NSNumber class]]) {
            [menuItem setKeyEquivalentModifierMask:[modifierMask unsignedIntegerValue]];
        }
        [GNUStepMenuImporter applyImagesFromItemData:itemData toItem:menuItem];

        id submenuData = [itemData objectForKey:@"submenu"];
        NSArray *itemPath = [path arrayByAddingObject:@(i)];

        if ([submenuData isKindOfClass:[NSDictionary class]]) {
            NSMenu *submenu = [self menuFromData:submenuData
                                         windowId:windowId
                                       clientName:clientName
                                            path:itemPath];
            if (submenu) {
                [menuItem setSubmenu:submenu];
            }
        } else {
            [menuItem setTarget:[GNUStepMenuActionHandler class]];
            [menuItem setAction:@selector(performMenuAction:)];

            // Build a safe representedObject using simple types
            NSArray *safeIndexPath = [NSArray arrayWithArray:itemPath];
            NSMutableDictionary *repObj = [@{ @"windowId": @(windowId),
                                              @"clientName": clientName ?: @"",
                                              @"indexPath": safeIndexPath } mutableCopy];
            /* A client whose program does not react to the key combination
               shown here (GTK shows Command for its Control) lets Menu grab
               the shortcut and activate the item itself. */
            if ([[itemData objectForKey:@"shortcutViaMenu"] boolValue]) {
                repObj[@"shortcutViaMenu"] = @YES;
            }
            [menuItem setRepresentedObject:repObj];
        }

        [menu addItem:menuItem];
    }

    return menu;
}

- (void)deferredMenuCheck:(NSTimer *)timer
{
    NSDictionary *userInfo = [timer userInfo];
    NSNumber *windowIdNum = [userInfo objectForKey:@"windowId"];
    if (!windowIdNum) {
        return;
    }

    unsigned long windowId = [windowIdNum unsignedLongValue];

    if ([self hasMenuForWindow:windowId] && self.appMenuWidget) {
        [self.appMenuWidget checkAndDisplayMenuForNewlyRegisteredWindow:windowId];
    }
}

@end
