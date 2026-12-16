/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBBarController.h"
#import "MBCore.h"
#import "MBAppNames.h"
#import "MBMenuNode.h"
#import "MBSystemMenu.h"
#import "MBXThread.h"
#import "MBXFocus.h"
#import "MenuInspector.h"
#import "MenuQuitPolicy.h"
#include <X11/Xlib.h>

/* Starts the bar, the X thread and the core, carries out what the user
   chooses on the bar, and answers the inspector of the A/B suite. */
@interface MBAppDelegate : NSObject <NSApplicationDelegate, MenuInspectorSource,
                                     MBXThreadDelegate, MBCoreDelegate>
@property (nonatomic, strong) MBBarController *bar;
@property (nonatomic, strong) MBCore *core;
@property (nonatomic, strong) MBXThread *xThread;
@end

/* The added menu's Quit, on the X thread: the windows of the program in
   front close as their close buttons would close them, if it is still the
   program the menu was for (old MenuQuitController). */
static void MBCloseWindowsOfProgram(Display *display, NSDictionary *armed)
{
    NSDictionary *front = MBXWindowRecord(display, MBXActiveWindow(display));
    if (front == nil) {
        front = MBXWindowRecord(display, [armed[@"window"] unsignedLongValue]);
    }
    long pid = [front[@"pid"] longValue];
    BOOL same = pid > 0 && [armed[@"pid"] longValue] > 0
        ? pid == [armed[@"pid"] longValue]
        : (front[@"class"] != nil && [front[@"class"] isEqual:armed[@"class"]]);
    if (!same) {
        return;
    }
    NSMutableArray *records = [NSMutableArray array];
    for (NSNumber *window in MBXClientList(display)) {
        NSDictionary *record = MBXWindowRecord(display, (Window)[window unsignedLongValue]);
        if (record != nil) {
            [records addObject:record];
        }
    }
    Atom protocols = XInternAtom(display, "WM_PROTOCOLS", False);
    Atom deleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", False);
    for (NSNumber *window in MenuQuitWindowsToClose(records, front)) {
        XEvent event;
        memset(&event, 0, sizeof event);
        event.xclient.type = ClientMessage;
        event.xclient.window = (Window)[window unsignedLongValue];
        event.xclient.message_type = protocols;
        event.xclient.format = 32;
        event.xclient.data.l[0] = (long)deleteWindow;
        event.xclient.data.l[1] = CurrentTime;
        XSendEvent(display, event.xclient.window, False, NoEventMask, &event);
    }
    XFlush(display);
}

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
    [self.core start];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(menuBeganTracking:)
               name:NSMenuDidBeginTrackingNotification object:nil];
    [nc addObserver:self selector:@selector(menuEndedTracking:)
               name:NSMenuDidEndTrackingNotification object:nil];

    self.xThread = [[MBXThread alloc] initWithDelegate:self];
    /* Focus changes reach the core while a menu is open too; it holds them
       until tracking ends. */
    self.xThread.runLoopModes = @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode,
                                   NSModalPanelRunLoopMode ];
    if (![self.xThread start]) {
        NSLog(@"MenuNext: no X connection of its own; the bar follows no window");
    }
    [[MenuInspector sharedInspector] startWithSource:self];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return NO;
}

- (void)showMenus:(NSArray *)nodes
{
    [self.bar showMenus:nodes target:self action:@selector(chooseItem:)];
}

#pragma mark - Events

- (void)xThreadReportedFocus:(MBFocusReport *)report
{
    [self.core handleFocusReport:report];
}

- (void)xThreadReportedWindowGone:(unsigned long)window
{
    [self.core handleWindowGone:window];
}

- (void)core:(MBCore *)core showMenus:(NSArray *)nodes
{
    (void)core;
    [self showMenus:nodes];
}

- (void)menuBeganTracking:(NSNotification *)notification
{
    if ([notification object] == self.bar.shownMenu) {
        [self.core barMenuBeganTracking];
    }
}

- (void)menuEndedTracking:(NSNotification *)notification
{
    [self.core menuEndedTracking:[notification object] barMenu:self.bar.shownMenu];
}

#pragma mark - What the user chooses

- (void)chooseItem:(NSMenuItem *)sender
{
    MBMenuNode *node = [sender representedObject];
    NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
    if (token[@"quit"] != nil) {
        NSDictionary *armed = token[@"quit"];
        [self.xThread perform:^(Display *display) {
            MBCloseWindowsOfProgram(display, armed);
        }];
    } else if (token[@"open"] != nil) {
        [[NSWorkspace sharedWorkspace] openFile:token[@"open"]];
    } else if (token[@"pane"] != nil) {
        [self openPreferencePane:token[@"pane"]];
    } else if ([token[@"command"] isEqualToString:@"preferences"]) {
        [self openPreferencePane:nil];
    } else {
        /* Search, About, Force Quit and the power commands come with the
           slices that build them (S7, S8). */
        NSLog(@"MenuNext: \"%@\" is not available yet", node.title);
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

- (NSMenu *)inspectorShownMenu
{
    return self.bar.shownMenu;
}

- (NSArray *)inspectorExtras
{
    return @[];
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
    /* The X thread has a connection of its own next to the backend's. */
    if (!XInitThreads()) {
        fprintf(stderr, "MenuNext: no X11 thread support\n");
        return 1;
    }
    @autoreleasepool {
        /* The name every desktop program knows the menu server by: the
           theme's menu client stays out of the process called Menu, and the
           user's settings are read from the same defaults domain as the old
           Menu's.  Set before anything reads the defaults or loads bundles. */
        [[NSProcessInfo processInfo] setProcessName:@"Menu"];
        NSApplication *app = [NSApplication sharedApplication];
        MBAppDelegate *delegate = [[MBAppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
