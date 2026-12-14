/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSMenuExtraContext.h"
#import "MenuExtraManager.h"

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

@end
