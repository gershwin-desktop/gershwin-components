/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate.h"
#import "PRProfilerWindowController.h"
#import "PRObjectCensusController.h"
#import "PRMemoryWindowController.h"

@implementation AppDelegate

- (void)buildMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Profiler", nil)];

    id<NSMenuItem> appItem = [menu addItemWithTitle:NSLocalizedString(@"Profiler", nil)
                                           action:NULL
                                    keyEquivalent:@""];
    NSMenu *app = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Profiler", nil)];
    [app addItemWithTitle:NSLocalizedString(@"About Profiler", nil)
                   action:@selector(orderFrontStandardAboutPanel:)
            keyEquivalent:@""];
    [app addItem:[NSMenuItem separatorItem]];
    id<NSMenuItem> servicesItem = [app addItemWithTitle:NSLocalizedString(@"Services", nil)
                                               action:NULL
                                        keyEquivalent:@""];
    NSMenu *services = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Services", nil)];
    [app setSubmenu:services forItem:servicesItem];
    [NSApp setServicesMenu:services];
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:NSLocalizedString(@"Hide Profiler", nil)
                   action:@selector(hide:)
            keyEquivalent:@"h"];
    [app addItemWithTitle:NSLocalizedString(@"Hide Others", nil)
                   action:@selector(hideOtherApplications:)
            keyEquivalent:@""];
    [app addItemWithTitle:NSLocalizedString(@"Show All", nil)
                   action:@selector(unhideAllApplications:)
            keyEquivalent:@""];
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:NSLocalizedString(@"Quit Profiler", nil)
                   action:@selector(terminate:)
            keyEquivalent:@"q"];
    [menu setSubmenu:app forItem:appItem];

    id<NSMenuItem> profileItem = [menu addItemWithTitle:NSLocalizedString(@"Profile", nil)
                                               action:NULL
                                        keyEquivalent:@""];
    NSMenu *profile = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Profile", nil)];
    [[profile addItemWithTitle:NSLocalizedString(@"Record...", nil)
                        action:@selector(startRecording:)
                 keyEquivalent:@"r"] setTarget:self];
    [[profile addItemWithTitle:NSLocalizedString(@"Stop", nil)
                        action:@selector(stopRecording:)
                 keyEquivalent:@"."] setTarget:self];
    [profile addItem:[NSMenuItem separatorItem]];
    [[profile addItemWithTitle:NSLocalizedString(@"Show Memory in Use...", nil)
                        action:@selector(showMemory:)
                 keyEquivalent:@"u"] setTarget:self];
    [[profile addItemWithTitle:NSLocalizedString(@"Watch Objects in Use...", nil)
                        action:@selector(watchObjects:)
                 keyEquivalent:@"j"] setTarget:self];
    [profile addItem:[NSMenuItem separatorItem]];
    [[profile addItemWithTitle:NSLocalizedString(@"Open Folded Stacks...", nil)
                        action:@selector(openFoldedStacks:)
                 keyEquivalent:@"o"] setTarget:self];
    [[profile addItemWithTitle:NSLocalizedString(@"Save Folded Stacks...", nil)
                        action:@selector(exportFoldedStacks:)
                 keyEquivalent:@"s"] setTarget:self];
    [menu setSubmenu:profile forItem:profileItem];

    id<NSMenuItem> editItem = [menu addItemWithTitle:NSLocalizedString(@"Edit", nil)
                                            action:NULL
                                     keyEquivalent:@""];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Edit", nil)];
    [edit addItemWithTitle:NSLocalizedString(@"Cut", nil) action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:NSLocalizedString(@"Copy", nil) action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:NSLocalizedString(@"Paste", nil) action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:NSLocalizedString(@"Select All", nil)
                    action:@selector(selectAll:)
             keyEquivalent:@"a"];
    [menu setSubmenu:edit forItem:editItem];

    id<NSMenuItem> windowItem = [menu addItemWithTitle:NSLocalizedString(@"Window", nil)
                                              action:NULL
                                       keyEquivalent:@""];
    NSMenu *window = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Window", nil)];
    [window addItemWithTitle:NSLocalizedString(@"Minimize", nil)
                      action:@selector(performMiniaturize:)
               keyEquivalent:@"m"];
    [window addItemWithTitle:NSLocalizedString(@"Zoom", nil)
                      action:@selector(performZoom:)
               keyEquivalent:@""];
    [window addItemWithTitle:NSLocalizedString(@"Close", nil)
                      action:@selector(performClose:)
               keyEquivalent:@"w"];
    [window addItem:[NSMenuItem separatorItem]];
    [window addItemWithTitle:NSLocalizedString(@"Bring All to Front", nil)
                      action:@selector(arrangeInFront:)
               keyEquivalent:@""];
    [menu setSubmenu:window forItem:windowItem];
    [NSApp setWindowsMenu:window];

    [NSApp setMainMenu:menu];
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    [self buildMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    _windowController = [[PRProfilerWindowController alloc] init];
    [_windowController showWindow:self];
    [[_windowController window] makeKeyAndOrderFront:self];
    [self openFileFromCommandLine];
}

/* "Profiler recording.folded" on the command line, and a file opened from
   the workspace, both land here. */
- (BOOL)application:(NSApplication *)application openFile:(NSString *)path
{
    (void)application;
    return [_windowController openProfileAtPath:path];
}

- (void)openFileFromCommandLine
{
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    NSFileManager *manager = [NSFileManager defaultManager];

    for (NSUInteger i = 1; i < [arguments count]; i++) {
        NSString *argument = [arguments objectAtIndex:i];
        if ([argument hasPrefix:@"-"])
            continue;
        if ([manager isReadableFileAtPath:argument]) {
            [_windowController openProfileAtPath:argument];
            return;
        }
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    (void)notification;
    [_windowController stopEverything];
    [_censusController stopEverything];
    [_memoryController stopEverything];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return YES;
}

- (void)startRecording:(id)sender
{
    [_windowController startRecording:sender];
}

- (void)stopRecording:(id)sender
{
    [_windowController stopRecording:sender];
}

/* Where a running program's memory sits needs neither a recording nor any
   preparation, so it is a window of its own rather than a profile. */
- (void)showMemory:(id)sender
{
    (void)sender;
    if (_memoryController == nil)
        _memoryController = [[PRMemoryWindowController alloc] init];
    [_memoryController showWindow:self];
    [[_memoryController window] makeKeyAndOrderFront:self];
}

/* The object census is a watch on a running program rather than a reading
   of a recording, so it lives in a window of its own. */
- (void)watchObjects:(id)sender
{
    (void)sender;
    if (_censusController == nil)
        _censusController = [[PRObjectCensusController alloc] init];
    [_censusController showWindow:self];
    [[_censusController window] makeKeyAndOrderFront:self];
}

- (void)openFoldedStacks:(id)sender
{
    [_windowController openFoldedStacks:sender];
}

- (void)exportFoldedStacks:(id)sender
{
    [_windowController exportFoldedStacks:sender];
}

/* The profile items target the delegate so they work whichever window is
   key, which keeps the window controller out of the responder chain; it
   still knows best whether a recording can start or stop. */
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    return [_windowController validateMenuItem:item];
}

@end
