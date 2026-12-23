/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSMenuExtraContext.h"
#import "MenuExtraManager.h"

/* The part of the Workspace's Distributed Objects interface used here. */
@protocol GSMenuExtraURLOpening
- (BOOL)application:(NSApplication *)app openURL:(NSURL *)url;
@end

@implementation GSMenuExtraContext

- (instancetype)initWithManager:(MenuExtraManager *)manager
                     identifier:(NSString *)identifier
{
    self = [super init];
    if (self) {
        _manager = manager;
        _identifier = [identifier copy];
    }
    return self;
}

- (void)invalidatePresentation
{
    [_manager refreshExtraWithIdentifier:_identifier];
}

- (void)invalidateWidth
{
    [_manager invalidateWidthForExtraWithIdentifier:_identifier];
}

- (NSMenuItem *)preferencesItemForPane:(NSString *)paneName label:(NSString *)label
{
    NSString *title = [NSString stringWithFormat:
        NSLocalizedString(@"Open %@ Preferences...", @"Menu extra: opens the extra's pane in System Preferences"),
        label];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:@selector(openPreferencePaneOfItem:)
                                           keyEquivalent:@""];
    [item setRepresentedObject:paneName];
    [item setTarget:self];
    return item;
}

- (void)openPreferencePaneOfItem:(NSMenuItem *)sender
{
    [self openPreferencePane:[sender representedObject]];
}

- (void)openPreferencePane:(NSString *)paneName
{
    NSString *appPath = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"SystemPreferences"];
    NSString *execPath = appPath != nil ? [[NSBundle bundleWithPath:appPath] executablePath] : nil;
    if (execPath == nil) {
        NSLog(@"Menu: SystemPreferences not found, cannot open the %@ pane", paneName);
        NSBeep();
        return;
    }
    /* A task rather than NSWorkspace: launchApplication: would wait on
       the app over Distributed Objects, on the thread that draws every
       menu bar, and cannot say which pane to open. */
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:execPath];
    [task setArguments:@[paneName]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"Menu: could not open the %@ pane: %@", paneName, e);
        NSBeep();
    }
}

/* Hand the URL to the running Workspace over DO.  Workspace resolves the
   user's default browser itself (mime-apps rules and the browser's desktop
   file), which NSWorkspace openURL: cannot do for plain browsers: it
   launches the handler with -GSOpenURL, which they ignore, and the scheme
   map lists no browser.  The call runs off the main thread because Workspace
   may answer slowly or show an alert, and the menu must never freeze. */
- (void)openURLInBrowser:(NSURL *)url
{
    if (!url) {
        return;
    }
    [NSThread detachNewThreadSelector:@selector(sendURLToWorkspace:)
                             toTarget:self
                           withObject:url];
}

- (void)sendURLToWorkspace:(NSURL *)url
{
    @autoreleasepool {
        BOOL opened = NO;
        @try {
            id<GSMenuExtraURLOpening> workspace = (id)[NSConnection
                rootProxyForConnectionWithRegisteredName:@"Workspace"
                                                    host:@""];
            opened = (workspace != nil)
                && [workspace application:nil openURL:url];
        } @catch (NSException *e) {
            NSLog(@"Menu: Workspace failed to open %@: %@", [url absoluteString], e);
        }
        if (!opened) {
            NSLog(@"Menu: could not open %@ through Workspace", [url absoluteString]);
            NSBeep();
        }
    }
}

@end
