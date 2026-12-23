/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBBarController.h"
#import "MBBarWindow.h"
#import "MBCore.h"
#import "MBAppNames.h"
#import "MBMenuNode.h"
#import "MBSystemMenu.h"
#import "MBXThread.h"
#import "MBXFocus.h"
#import "MBDOThread.h"
#import "MBNativeSource.h"
#import "MBXGrabs.h"
#import "MBShortcutSet.h"
#import "MBMenuKeyboard.h"
#import "MBBarMenuView.h"
#import "MBSystemCommands.h"
#import "MBSystemHost.h"
#import "MBPowerKeyDevice.h"
#import "MBDBus.h"
#import "MBDBusMenuSource.h"
#import "MBGMenuSource.h"
#import "MBQuitAction.h"
#import "MBMediaKeys.h"
#import "MBMediaHub.h"
#import "MBMPRIS.h"
#import "MBSearchPanel.h"
#import "MBStatusItemsHost.h"
#import "MBTrayHost.h"
#import "MBXEmbedTray.h"
#import "MenuApplicationActivation.h"
#import "MBLifecycle.h"
#import "MBTakeover.h"
#import "MBCrashHandler.h"
#import "MenuInspector.h"
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <math.h>

/* What Menu asks the Workspace for over Distributed Objects: the
   Workspace serves its application delegate under the name "Workspace",
   and this is its own method, the one a double click on a folder runs.
   The signature must match the Workspace's exactly. */
@protocol MBWorkspaceViewers <NSObject>
- (void)newViewerAtPath:(NSString *)path;
@end

/* Starts the bar, the X thread and the core, carries out what the user
   chooses on the bar, and answers the inspector of the A/B suite. */
@interface MBAppDelegate : NSObject <NSApplicationDelegate, MenuInspectorSource,
                                     MBXThreadDelegate, MBCoreDelegate,
                                     MBNativeSourceDelegate, MBXGrabsDelegate,
                                     MBDBusMenuSourceDelegate, MBGMenuSourceDelegate>
@property (nonatomic, strong) MBBarController *bar;
@property (nonatomic, strong) MBCore *core;
@property (nonatomic, strong) MBXThread *xThread;
@property (nonatomic, strong) MBDOThread *doThread;
@property (nonatomic, strong) MBNativeSource *nativeSource;
@property (nonatomic, strong) MBXGrabs *grabs;
@property (nonatomic, strong) MBMenuKeyboard *menuKeyboard;
@property (nonatomic, strong) MBDBus *dbus;
@property (nonatomic, strong) MBDBusMenuSource *dbusSource;
@property (nonatomic, strong) MBGMenuSource *gmenuSource;
@property (nonatomic, strong) MBMediaKeys *mediaKeys;
@property (nonatomic, strong) MBMediaHub *mediaHub;
@property (nonatomic, strong) MBSearchPanel *search;
@property (nonatomic, strong) MBStatusItemsHost *statusItems;
@property (nonatomic, strong) MBTrayHost *tray;
@property (nonatomic, strong) MBXEmbedTray *xembedTray;
/* The programs with menus of their own, as the core last said. */
@property (nonatomic, copy) NSArray *applicationPIDs;
/* The menus on the bar as the core last gave them (the system menu
   first), and the bar menu's title. */
@property (nonatomic, copy) NSArray *shownNodes;
@property (nonatomic, copy) NSString *shownTitle;
/* The window the last focus report named. */
@property (nonatomic, assign) unsigned long frontWindow;
/* Menu requests of the core made before the sources started:
   [window, pid] each. */
@property (nonatomic, copy) NSArray *earlyRequests;
/* Gives freed memory back once the bar is quiet after work. */
@property (nonatomic, strong) MBQuietMemoryRelease *memoryRelease;
@end

/* Seconds of quiet after activity until the freed memory is given back:
   after the start, by then the names thread, the status items' first
   refresh and the first D-Bus and Distributed Objects replies are done;
   after window switches, the focus reports, menu reads and replies. */
static const NSTimeInterval MBQuietMemoryDelay = 3.0;

@implementation MBAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    self.bar = [[MBBarController alloc] init];
    [self.bar showBar];

    self.core = [[MBCore alloc] init];
    self.core.delegate = self;
    self.core.isOwnWindow = ^BOOL(unsigned long window) {
        return [NSApp windowWithWindowNumber:(NSInteger)window] != nil;
    };
    self.core.systemMenu = ^MBMenuNode *(void) {
        return MBSystemMenuCurrent();
    };
    self.core.nameForRecord = ^NSString *(NSDictionary *record) {
        return [[MBAppNames sharedNames] nameForRecord:record];
    };
    /* Before the core starts: the system menu asks the host whether to
       offer Sleep when it is first built (S8). */
    MBSystemHost *systemHost = [[MBSystemHost alloc] init];
    [MBSystemCommands shared].host = systemHost;
    [self.core start];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(menuBeganTracking:)
               name:NSMenuDidBeginTrackingNotification object:nil];
    [nc addObserver:self selector:@selector(menuEndedTracking:)
               name:NSMenuDidEndTrackingNotification object:nil];
    [nc addObserver:self selector:@selector(dropdownWillOpen:)
               name:MBDropdownWillOpenNotification object:nil];
    [nc addObserver:self selector:@selector(barPressed:)
               name:MBBarPressNotification object:nil];
    [nc addObserver:self selector:@selector(dropdownDidClose:)
               name:MBDropdownDidCloseNotification object:nil];
    /* The folders of the Menu Items folder are read as they open (Q444),
       and the submenus of a DBusMenu program filled (Q168). */
    __weak MBAppDelegate *weakDelegate = self;
    MBBarSetChildrenReader(^NSArray *(MBMenuNode *node) {
        NSString *folder = [node.token isKindOfClass:[NSDictionary class]] ? node.token[@"folder"]
                                                                          : nil;
        return folder != nil ? MBSystemMenuFolderItems(folder) : [weakDelegate openingItemsOf:node];
    });

    self.xThread = [[MBXThread alloc] initWithDelegate:self];
    /* Focus changes reach the core while a menu is open too; it holds them
       until tracking ends. */
    self.xThread.runLoopModes = MBRunLoopModes();
    __weak MBXThread *weakThread = self.xThread;
    self.grabs = [[MBXGrabs alloc] initWithDelegate:self post:^(void (^block)(void)) {
        [weakThread postToMain:block];
    }];
    self.xThread.keyHandler = self.grabs;
    MBXGrabs *grabs = self.grabs;
    /* The media keys (S9), grabbed whatever the bar shows (Q337); their
       backends are probed off the main thread from now on (Q339). */
    self.mediaKeys = [[MBMediaKeys alloc] init];
    NSArray *mediaKeysyms = self.mediaKeys.keysyms;
    [self.xThread perform:^(Display *display) {
        (void)display;
        [grabs grabHardwareKeys:mediaKeysyms];
    }];
    self.menuKeyboard = [[MBMenuKeyboard alloc] initWithGrab:^(BOOL take) {
        [weakThread perform:^(Display *display) {
            (void)display;
            if (take) {
                [grabs grabKeyboard];
            } else {
                [grabs ungrabKeyboard];
            }
        }];
    }];
    /* The power button of the kernel's input devices, where the X server
       does not deliver XF86PowerOff (Q396); read in the X thread's poll(). */
    __weak MBAppDelegate *weakSelf = self;
    self.menuKeyboard.barMenu = ^NSMenu *(void) {
        return weakSelf.bar.shownMenu;
    };
    [self.xThread watchDescriptors:MBPowerKeyDeviceOpenAll()
                           handler:^BOOL(int fd, short revents) {
        return MBPowerKeyDeviceDrain(fd, revents, ^(BOOL pressed) {
            [weakThread postToMain:^{
                [weakSelf grabsPowerKeyPressed:pressed];
            }];
        });
    }];
    /* A quit request, or another Menu taking over the display, ends
       MenuNext in order (S10). */
    MBLifecycleWatch(self.xThread);
    if (![self.xThread start]) {
        NSLog(@"MenuNext: no X connection of its own; the bar follows no window");
    } else {
        /* The first menus follow the bar at once: the X thread's first
           focus report is handled now, not after the rest of the start
           (status items, search, the sources), which held it up by about
           50 ms (R1).  Bounded, so a slow X server only delays the rest. */
        [self.xThread deliverFirstReportWithin:0.25];
    }

    /* The status items (S11) at the bar's right end; their menus take the
       keyboard as the titles' do. */
    self.statusItems = [[MBStatusItemsHost alloc] initWithBar:self.bar];
    MBMenuKeyboard *menuKeyboard = self.menuKeyboard;
    self.statusItems.trackingChanged = ^(BOOL began) {
        if (began) {
            [menuKeyboard beginTracking];
        } else {
            [menuKeyboard endTracking];
        }
    };
    [self.statusItems loadBundles];
    /* The X system tray (XEmbed): the icons of programs without a D-Bus
       tray, Wine's among them, as status items left of Menu's own. */
    self.xembedTray = [[MBXEmbedTray alloc] init];
    self.xembedTray.runLoopModes = MBRunLoopModes();
    [self.xembedTray start];
    /* The search of Command-Space (S7): its box takes the keyboard from
       the programs' key grabs while it is open, and gives the keyboard
       back on the X thread. */
    self.search = [[MBSearchPanel alloc] init];
    self.search.xCommand = ^(void (^command)(Display *display)) {
        [weakThread perform:command];
    };
    self.search.keyboardTaken = ^(BOOL taken) {
        [weakSelf grabShortcuts];
    };
    self.search.choose = ^(MBMenuNode *node) {
        [weakSelf activateNode:node];
    };
    /* The first menus were shown before the search was there. */
    self.search.menus = self.shownNodes;
    /* DBusMenu programs (S5), on the main run loop; without a session bus
       there is no such source (Q146). */
    self.dbus = [MBDBus sessionBus];
    if (self.dbus != nil) {
        self.dbus.runLoopModes = MBRunLoopModes();
        [self.dbus start];
        self.dbusSource = [[MBDBusMenuSource alloc] initWithBus:self.dbus];
        self.dbusSource.runLoopModes = MBRunLoopModes();
        self.dbusSource.xCommand = ^(void (^command)(Display *display)) {
            [weakThread perform:command];
        };
        self.dbusSource.delegate = self;
        [self.dbusSource start];
        [self.dbusSource windowCameForward:self.frontWindow];
        self.gmenuSource = [[MBGMenuSource alloc] initWithBus:self.dbus];
        self.gmenuSource.runLoopModes = MBRunLoopModes();
        self.gmenuSource.xCommand = self.dbusSource.xCommand;
        self.gmenuSource.delegate = self;
        [self.gmenuSource start];
        /* The freedesktop tray's items, as status items of the host. */
        self.tray = [[MBTrayHost alloc] initWithBus:self.dbus];
        [self.tray start];
    }
    /* The system menu went up before the X thread was there. */
    [self grabShortcuts];
    [[MenuInspector sharedInspector] startWithSource:self];

    /* Started after the X thread, so a program that pushes its menus as
       soon as the server name appears finds the window it names followed. */
    self.doThread = [[MBDOThread alloc] init];
    self.nativeSource = [[MBNativeSource alloc] initWithThread:self.doThread
                                                     serverName:MBNativeServerName
                                                   clientPrefix:MBNativeClientPrefix];
    systemHost.xThread = self.xThread;
    systemHost.doThread = self.doThread;
    self.nativeSource.delegate = self;
    self.nativeSource.runLoopModes = self.xThread.runLoopModes;
    [self.nativeSource startWithRegistered:nil];
    /* What the core asked for while the first report was handled, before
       the sources were there. */
    NSArray *early = self.earlyRequests;
    self.earlyRequests = nil;
    for (NSArray *request in early) {
        [self core:self.core requestMenuForWindow:[request[0] unsignedLongValue]
               pid:(pid_t)[request[1] intValue]];
    }
    /* The media hub (S9): MPRIS on the D-Bus connection, the native
       player and the media control service on the DO thread. */
    MBMPRIS *mpris = self.dbus != nil ? [[MBMPRIS alloc] initWithBus:self.dbus] : nil;
    self.mediaHub = [[MBMediaHub alloc] initWithMPRIS:mpris thread:self.doThread
                                           nativeName:GSMediaPlayer2PlayerServiceName];
    self.mediaHub.runLoopModes = MBRunLoopModes();
    [self.mediaHub startServing:GSMediaControlServiceName];
    MBMediaHub *hub = self.mediaHub;
    self.mediaKeys.transport = ^(NSString *command) {
        [hub send:command];
    };
    /* The start allocates and frees a lot (the status items' bundles, the
       names read on their thread, the first menus and replies); about 2 MB
       of it stayed resident as free heap pages.  Given back once that work
       is done, as the old Menu does after its icons are read.  Window
       switches leave about 0.7 MB more in the worker threads' arena, so
       the same is done whenever the bar goes quiet after work. */
    self.memoryRelease = [[MBQuietMemoryRelease alloc] initWithQuiet:MBQuietMemoryDelay
                                                                modes:MBRunLoopModes()
                                                              release:^{
        MBLifecycleReleaseFreedMemory();
    }];
    [self.memoryRelease noteActivity];
}

/* In order (Q427): the X system tray, whose icons go back to the root,
   then the X thread, which ends the power key's reading, and whose closed
   connection releases the key grabs and the display's Menu selection.
   The Distributed Objects thread never ends (S07); the process ends with
   it. */
- (void)applicationWillTerminate:(NSNotification *)notification
{
    (void)notification;
    [self.xembedTray stop];
    [self.xThread stop];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return NO;
}

/* The inspector of the old Menu names each top-level menu's source; the
   one MenuNext is built with may not know sources yet.  The application
   menu Menu made itself (the Quit it added or moved, Q266, Q285) is left
   unnamed, so the inspector calls it Menu's own ("menu"), as the old Menu's
   does: the program gave none of it. */
static void MBNoteSources(NSMenu *bar, NSArray *nodes, NSString *source)
{
    SEL note = @selector(noteSource:forItem:);
    if (source == nil || ![MenuInspector respondsToSelector:note]) {
        return;
    }
    NSArray *items = [bar itemArray];
    for (NSUInteger i = 1; i < [items count]; i++) {
        MBMenuNode *node = i < [nodes count] ? nodes[i] : nil;
        if (node.role == MBMenuRoleApplicationMenu) {
            continue;
        }
        [MenuInspector performSelector:note withObject:source withObject:items[i]];
    }
}

#pragma mark - Events

- (void)xThreadReportedFocus:(MBFocusReport *)report
{
    self.frontWindow = report.window;
    [self.memoryRelease noteActivity];
    [self.search activeWindowChanged:report.window pid:(pid_t)[report.record[@"pid"] intValue]];
    [self.dbusSource windowCameForward:report.window];
    [self.core handleFocusReport:report];
}

- (void)xThreadReportedWindowGone:(unsigned long)window
{
    [self.dbusSource windowGone:window];
    [self.gmenuSource windowGone:window];
    [self.core handleWindowGone:window];
}

- (void)core:(MBCore *)core showMenus:(NSArray *)nodes title:(NSString *)title
{
    (void)core;
    self.shownNodes = nodes;
    self.shownTitle = title;
    self.search.menus = nodes;
    [self.memoryRelease noteActivity];
    [self.bar showMenus:nodes title:title target:self action:@selector(chooseItem:)];
    [self grabShortcuts];
}

- (void)core:(MBCore *)core patchMenus:(NSArray *)nodes
{
    (void)core;
    self.shownNodes = nodes;
    self.search.menus = nodes;
    [self.bar patchMenus:nodes];
    [self grabShortcuts];
}

/* The key grabs follow the menus on the bar, one batch per change; a
   program without a window gives Menu all its keys (Q223, Q224).  While
   the search box has the keyboard only Menu's own keys stay (Q254). */
- (void)grabShortcuts
{
    NSArray *nodes = self.shownNodes;
    if (self.search.isOpen && [nodes count] > 0) {
        nodes = @[ nodes[0] ];
    }
    MBBarState state = self.core.state;
    pid_t windowless = state.shows == MBBarShowsApplicationMenus && !self.search.isOpen
        ? state.pid : 0;
    MBXGrabs *grabs = self.grabs;
    if (nodes == nil || grabs == nil) {
        return;
    }
    [self.xThread perform:^(Display *display) {
        (void)display;
        [grabs grabMenus:nodes windowlessPID:windowless];
    }];
}

- (void)grabsChoseShortcut:(MBShortcut *)shortcut
{
    if (!shortcut.desktop) {
        [self.bar blinkTitle:shortcut.menuTitle];
    }
    [self activateNode:shortcut.node];
}

/* The power key, from the X grab or an input device (S8). */
- (void)grabsPowerKeyPressed:(BOOL)pressed
{
    if (pressed) {
        [[MBSystemCommands shared] powerKeyPressed];
    } else {
        [[MBSystemCommands shared] powerKeyReleased];
    }
}

/* A media key (S9). */
- (void)grabsPressedHardwareKey:(unsigned long)keysym
{
    [self.mediaKeys pressKeysym:keysym];
}

- (void)grabsReadMenuKey:(unichar)character keycode:(unsigned int)keycode
{
    [self.menuKeyboard deliverCharacter:character keycode:keycode];
}

/* A desktop shortcut another program holds does nothing; said once
   (Q228). */
- (void)grabsRefusedShortcuts:(NSArray *)shortcuts
{
    for (MBShortcut *shortcut in shortcuts) {
        NSLog(@"MenuNext: another program holds the shortcut of \"%@\"; it does nothing",
              shortcut.node.title);
    }
}

- (void)core:(MBCore *)core requestMenuForWindow:(unsigned long)window pid:(pid_t)pid
{
    (void)core;
    if (self.nativeSource == nil) {
        /* The first focus report comes before the sources start. */
        self.earlyRequests = [(self.earlyRequests ?: @[]) arrayByAddingObject:@[ @(window), @(pid) ]];
        return;
    }
    [self.nativeSource requestMenuForWindow:window pid:pid];
    [self.dbusSource requestMenuForWindow:window];
    [self.gmenuSource requestMenuForWindow:window];
}

/* The window manager's switcher lists the programs with menus of their
   own, windowless ones included (Q115). */
- (void)core:(MBCore *)core applicationsWithMenus:(NSArray *)pids
{
    (void)core;
    self.applicationPIDs = pids;
    [self.xThread perform:^(Display *display) {
        NSMutableData *buffer = [NSMutableData dataWithLength:([pids count] + 1) * sizeof(long)];
        long *values = [buffer mutableBytes];
        for (NSUInteger i = 0; i < [pids count]; i++) {
            values[i] = [pids[i] longValue];
        }
        XChangeProperty(display, DefaultRootWindow(display),
                        XInternAtom(display, "_MENU_APPLICATIONS", False), XA_CARDINAL, 32,
                        PropModeReplace, (unsigned char *)values, (int)[pids count]);
        XFlush(display);
    }];
}

- (void)nativeSource:(MBNativeSource *)source didReceive:(MBNativeEvent *)event
{
    (void)source;
    MBMenuNode *states = event.menu;
    NSArray *triples = event.triples;
    switch (event.kind) {
        case MBNativeEventMenu:
            [self.core registerMenu:event.menu forWindow:event.window client:event.client
                                pid:event.pid
                             source:event.toolkit ? @"toolkitModule" : @"gnustep"];
            break;
        case MBNativeEventStates: {
            [self.core changeMenuOfWindow:event.window client:event.client pid:event.pid
                                     with:^MBMenuNode *(MBMenuNode *menu) {
                                         return MBMenuNodeWithStatesOf(menu, states);
                                     }];
            break;
        }
        case MBNativeEventFlatStates: {
            [self.core changeMenuOfWindow:event.window client:event.client pid:event.pid
                                     with:^MBMenuNode *(MBMenuNode *menu) {
                                         return MBMenuNodeWithFlatStates(menu, triples);
                                     }];
            break;
        }
        case MBNativeEventUnregister:
            [self.core unregisterWindow:event.window client:event.client pid:event.pid];
            break;
        case MBNativeEventClientGone:
            [self.core forgetClient:event.client];
            break;
        case MBNativeEventBlink: {
            /* Only for the program whose menus are on the bar. */
            MBBarState state = self.core.state;
            if ((state.shows == MBBarShowsWindowMenus
                 || state.shows == MBBarShowsApplicationMenus)
                && state.pid == event.pid) {
                [self.bar blinkTitle:event.title];
            }
            break;
        }
    }
}

- (void)dbusMenuSource:(MBDBusMenuSource *)source didReceive:(MBDBusMenuEvent *)event
{
    (void)source;
    switch (event.kind) {
        case MBDBusMenuEventMenu:
            [self.core registerMenu:event.menu forWindow:event.window client:event.client
                                pid:event.pid source:@"dbusmenu"];
            break;
        case MBDBusMenuEventUnregister:
            [self.core unregisterWindow:event.window client:event.client pid:event.pid];
            break;
        case MBDBusMenuEventClientGone:
            [self.core forgetClient:event.client];
            break;
    }
}

- (void)gmenuSource:(MBGMenuSource *)source hasMenu:(MBMenuNode *)menu
          forWindow:(unsigned long)window client:(NSString *)client
{
    (void)source;
    /* No process number: in a sandbox the window and the bus name others. */
    [self.core registerMenu:menu forWindow:window client:client pid:0 source:@"gtkMenus"];
}

- (void)gmenuSource:(MBGMenuSource *)source lostMenuOfWindow:(unsigned long)window
             client:(NSString *)client
{
    (void)source;
    [self.core unregisterWindow:window client:client pid:0];
}

- (void)gmenuSource:(MBGMenuSource *)source clientGone:(NSString *)client
{
    (void)source;
    [self.core forgetClient:client];
}

/* A press on the bar: what the user put into the Menu Items folder since
   (Q444), and what the program changed in its menus without a word (Q117),
   is shown before the menu it opens is tracked. */
- (void)barPressed:(NSNotification *)notification
{
    (void)notification;
    [self.core systemMenuMayHaveChanged];
    unsigned long window = 0;
    NSString *client = [self.core shownClient:&window];
    [self.nativeSource menuBarPressedForWindow:window client:client];
}

/* The items of a DBusMenu program's submenu that is opening: the program
   fills some only now (Q168).  They come to the core as a menu event,
   which it holds as long as a menu is open; so the submenu asks for them. */
/* The source whose programs hear of node's opening and closing, nil for
   none. */
- (id)sourceOfSubmenu:(MBMenuNode *)node
{
    if (![node.token isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    if (node.token[@"gtk"] != nil) {
        return self.gmenuSource;
    }
    return node.token[@"dbus"] != nil ? self.dbusSource : nil;
}

- (NSArray *)openingItemsOf:(MBMenuNode *)node
{
    id source = [self sourceOfSubmenu:node];
    if (source == nil) {
        return nil;
    }
    unsigned long window = 0;
    [self.core shownClient:&window];
    [source openSubmenu:node forWindow:window];
    return [self.core currentChildrenOf:node];
}

- (void)dropdownDidClose:(NSNotification *)notification
{
    MBMenuNode *node = [notification object];
    id source = [self sourceOfSubmenu:node];
    if (source != nil) {
        unsigned long window = 0;
        [self.core shownClient:&window];
        [source closeSubmenu:node forWindow:window];
    }
}

- (void)dropdownWillOpen:(NSNotification *)notification
{
    /* Submenus read their icons as they open: the freed pages go back
       once the bar is quiet again (Q073). */
    (void)notification;
    [self.memoryRelease noteActivity];
}

- (void)menuBeganTracking:(NSNotification *)notification
{
    if ([notification object] == self.bar.shownMenu) {
        [self.search close];
        [self.core barMenuBeganTracking];
        [self.menuKeyboard beginTracking];
        unsigned long window = 0;
        NSString *client = [self.core shownClient:&window];
        if (client != nil) {
            [self.nativeSource menuBarBeganTrackingForWindow:window client:client];
        }
    }
}

/* Posted inside the toolkit's tracking, while the bar's menu view is
   still on the stack: the rest waits for the run loop, so neither closing
   the dropdown nor showing held menus pulls the view away under it. */
- (void)menuEndedTracking:(NSNotification *)notification
{
    [self performSelector:@selector(trackingEnded:)
               withObject:[notification object] ?: [NSNull null]
               afterDelay:0
                  inModes:MBRunLoopModes()];
}

- (void)trackingEnded:(id)menu
{
    menu = menu == [NSNull null] ? nil : menu;
    if (menu == nil || menu == self.bar.shownMenu) {
        [self.menuKeyboard endTracking];
        [self.bar closeDropdown];
    }
    [self.core menuEndedTracking:menu barMenu:self.bar.shownMenu];
}

#pragma mark - What the user chooses

- (void)chooseItem:(NSMenuItem *)sender
{
    [self activateNode:[sender representedObject]];
}

/* An item chosen in a menu or by its key: back to the source through its
   token (Q226). */
- (void)activateNode:(MBMenuNode *)node
{
    NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
    if (token[@"native"] != nil) {
        NSString *client = [self.core clientForWindow:[token[@"window"] unsignedLongValue]];
        [self.nativeSource activate:node client:client];
    } else if (token[@"quit"] != nil) {
        NSDictionary *armed = token[@"quit"];
        [self.xThread perform:^(Display *display) {
            MBQuitCloseProgramWindows(display, armed);
        }];
    } else if (token[@"dbus"] != nil) {
        unsigned long window = 0;
        [self.core shownClient:&window];
        NSEvent *event = [NSApp currentEvent];
        [self.dbusSource activate:node forWindow:window
                        timestamp:(uint32_t)llround([event timestamp] * 1000)];
    } else if (token[@"gtk"] != nil) {
        unsigned long window = 0;
        [self.core shownClient:&window];
        [self.gmenuSource activate:node forWindow:window];
    } else if (token[@"open"] != nil) {
        [self openPath:token[@"open"]];
    } else if (token[@"run"] != nil) {
        MBSearchLaunch(token[@"run"]);
    } else if ([token[@"command"] isEqualToString:@"search"]) {
        [self fillDBusSubmenus:self.shownNodes];
        [self.search toggleBelowBar:[self.bar.window frame]];
    } else if (token[@"pane"] != nil) {
        [self openPreferencePane:token[@"pane"]];
    } else if ([token[@"command"] isEqualToString:@"preferences"]) {
        [self openPreferencePane:nil];
    } else if ([MBSystemCommands performCommand:token[@"command"]]) {
        /* About, Force Quit, Sleep and the power commands (S8). */
    } else {
        NSLog(@"MenuNext: \"%@\" is not available yet", node.title);
    }
}

/* An application, folder or file opens in a process of its own (gopen),
   so Menu never waits for the program or the Workspace (Q393); a program
   that runs already without a window comes forward with its menus
   (Q016). */
- (void)openPath:(NSString *)path
{
    if (MBSystemMenuIsPlainFolder(path)) {
        [self openFolder:path];
        return;
    }
    MBSearchLaunch(@[ @"gopen", path ]);
    NSString *executable = MenuBundleExecutablePath(path);
    NSArray *pids = self.applicationPIDs;
    if (executable != nil && [pids count] > 0) {
        [self.xThread perform:^(Display *display) {
            MBSearchActivateWindowless(display, executable, pids);
        }];
    }
}

/* A folder opens in a viewer of its own, as a double click on it in the
   Workspace opens it; gopen does not show a plain folder as one.  The
   Workspace is asked on the Distributed Objects thread, so a busy or hung
   Workspace never holds up the bar (Q393); without a Workspace gopen
   still tries. */
- (void)openFolder:(NSString *)path
{
    MBDOThread *thread = self.doThread;
    [thread perform:^{
        BOOL asked = NO;
        @try {
            NSConnection *connection = [thread connectionTo:@"Workspace" died:nil];
            id proxy = [connection rootProxy];
            if (proxy != nil) {
                [proxy setProtocolForProxy:@protocol(MBWorkspaceViewers)];
                [(id<MBWorkspaceViewers>)proxy newViewerAtPath:path];
                asked = YES;
            }
        } @catch (NSException *exception) {
            [thread dropConnectionTo:@"Workspace"];
            NSLog(@"MenuNext: the Workspace did not open %@: %@", path, [exception reason]);
        }
        if (!asked) {
            dispatch_async(dispatch_get_main_queue(), ^{
                MBSearchLaunch(@[ @"gopen", path ]);
            });
        }
    }];
}

/* A DBusMenu program fills some submenus only when asked: they are asked
   before the search reads them, and come back as menu events (Q156). */
- (void)fillDBusSubmenus:(NSArray *)nodes
{
    unsigned long window = 0;
    [self.core shownClient:&window];
    for (MBMenuNode *node in nodes) {
        NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
        if (node.children != nil && [node.children count] == 0 && token[@"dbus"] != nil) {
            [self.dbusSource aboutToShow:node forWindow:window];
        }
        [self fillDBusSubmenus:node.children];
    }
}

/* System Preferences opens a pane named on its command line. */
- (void)openPreferencePane:(NSString *)pane
{
    NSArray *candidates = @[ @"/System/Applications/System Preferences.app",
                             @"/System/Applications/SystemPreferences.app" ];
    for (NSString *path in candidates) {
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        NSString *executable = [bundle executablePath];
        if (executable != nil) {
            [NSTask launchedTaskWithLaunchPath:executable
                                     arguments:pane != nil ? @[ pane ] : @[]];
            return;
        }
    }
}

#pragma mark - Inspector

- (NSDictionary *)inspectorBarState
{
    NSMutableDictionary *state = [MBBarStateProperties(self.core.state) mutableCopy];
    state[@"implementation"] = @"MenuNext";
    state[@"applicationName"] = self.core.applicationName ?: @"";
    return state;
}

/* The whole tree of what the bar shows, built for the inspector: the bar
   builds a dropdown only when it opens, and asking a menu to fill itself
   would change what a test measures. */
- (NSMenu *)inspectorShownMenu
{
    if (self.shownNodes == nil) {
        return nil;
    }
    NSMenu *menu = MBMenuFromNodes(self.shownTitle, self.shownNodes, nil, NULL);
    MBNoteSources(menu, self.shownNodes, self.core.shownSource);
    return menu;
}

- (NSArray *)inspectorExtras
{
    return [self.statusItems inspectorItems];
}

- (NSRect)inspectorBarFrame
{
    return [self.bar.window frame];
}

@end

int main(int argc, const char *argv[])
{
    (void)argc;
    (void)argv;
    /* First, so even a failure at start leaves a report (Q434). */
    MBCrashHandlerInstall();
    MBLifecycleLimitArenas();
    MBLifecycleIgnoreSignals();
    /* The X thread has a connection of its own next to the backend's. */
    if (!XInitThreads()) {
        fprintf(stderr, "MenuNext: no X11 thread support\n");
        return 1;
    }
    /* One Menu per display: the one there ends before this one puts up
       its bar and asks for the names (Q428). */
    if (!MBTakeOverDisplay()) {
        return 1;
    }
    @autoreleasepool {
        /* The name every desktop program knows the menu server by: the
           theme's menu client stays out of the process called Menu, and the
           user's settings are read from the same defaults domain as the old
           Menu's.  Set before anything reads the defaults or loads bundles. */
        [[NSProcessInfo processInfo] setProcessName:@"Menu"];
        /* The program names of the desktop entries are read while AppKit
           starts, so the first window's menus do not wait for them (R1). */
        [[MBAppNames sharedNames] performSelectorInBackground:@selector(prepare) withObject:nil];
        NSApplication *app = [NSApplication sharedApplication];
        MBAppDelegate *delegate = [[MBAppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
