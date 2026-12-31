/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AURequest.h"
#import "AUApplication.h"
#import "AUAlert.h"
#import "AUError.h"

@implementation AUApplication
{
    NSMutableArray *_controllers;
    BWLogWindowController *_log;
    BOOL _launched;
    BOOL _stayForLog;
    BOOL _receivedFiles;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _controllers = [NSMutableArray array];
        _log = [[BWLogWindowController alloc]
            initWithTitle:NSLocalizedString(@"Update Log", @"Title of the log window")];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(logClosed:)
                                                     name:NSWindowWillCloseNotification
                                                   object:[_log window]];
    }
    return self;
}

- (NSMenu *)submenuNamed:(NSString *)title in:(NSMenu *)main
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    [item setSubmenu:menu];
    [main addItem:item];
    return menu;
}

- (void)setUpMenu
{
    NSString *name = [[NSProcessInfo processInfo] processName];
    NSMenu *main = [[NSMenu alloc] initWithTitle:@""];

    NSMenu *app = [self submenuNamed:name in:main];
    [app addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"About %@", @""), name]
                   action:@selector(orderFrontStandardAboutPanel:)
            keyEquivalent:@""];
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Hide %@", @""), name]
                   action:@selector(hide:)
            keyEquivalent:@"h"];
    [app addItemWithTitle:NSLocalizedString(@"Hide Others", @"")
                   action:@selector(hideOtherApplications:)
            keyEquivalent:@""];
    [app addItemWithTitle:NSLocalizedString(@"Show All", @"")
                   action:@selector(unhideAllApplications:)
            keyEquivalent:@""];
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", @""), name]
                   action:@selector(terminate:)
            keyEquivalent:@"q"];

    NSMenu *file = [self submenuNamed:NSLocalizedString(@"File", @"") in:main];
    NSMenuItem *open = (NSMenuItem *)[file addItemWithTitle:NSLocalizedString(@"Open…", @"")
                                                    action:@selector(open:)
                                             keyEquivalent:@"o"];
    [open setTarget:self];

    NSMenu *edit = [self submenuNamed:NSLocalizedString(@"Edit", @"") in:main];
    [edit addItemWithTitle:NSLocalizedString(@"Copy", @"") action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:NSLocalizedString(@"Select All", @"")
                    action:@selector(selectAll:)
             keyEquivalent:@"a"];

    NSMenu *window = [self submenuNamed:NSLocalizedString(@"Window", @"") in:main];
    [window addItemWithTitle:NSLocalizedString(@"Minimize", @"")
                      action:@selector(performMiniaturize:)
               keyEquivalent:@"m"];
    [window addItem:[NSMenuItem separatorItem]];
    NSMenuItem *log = (NSMenuItem *)[window addItemWithTitle:NSLocalizedString(@"Update Log", @"")
                                                      action:@selector(showLog:)
                                               keyEquivalent:@"l"];
    [log setTarget:self];
    NSMenuItem *progress = (NSMenuItem *)[window addItemWithTitle:NSLocalizedString(@"Progress", @"")
                                                           action:@selector(showProgress:)
                                                    keyEquivalent:@""];
    [progress setTarget:self];
    [window addItem:[NSMenuItem separatorItem]];
    [window addItemWithTitle:NSLocalizedString(@"Close", @"")
                      action:@selector(performClose:)
               keyEquivalent:@"w"];
    [NSApp setWindowsMenu:window];
    [NSApp setMainMenu:main];
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    [self setUpMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    _launched = YES;
    /* Files opened from the desktop arrive right after launching; only when
       none came is the user asked for one. */
    [self performSelector:@selector(openIfIdle) withObject:nil afterDelay:0.5];
}

- (void)openIfIdle
{
    /* A file that could not be updated leaves nothing running, but it was
       the reason for this launch: ask for no other one. */
    if ([_controllers count] == 0) {
        if (!_receivedFiles) {
            [self open:nil];
        }
        [self quitIfDone];
    }
}

- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)sender
{
    return NO;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)filename
{
    [self updateFiles:@[ filename ]];
    return YES;
}

- (void)application:(NSApplication *)sender openFiles:(NSArray *)filenames
{
    [self updateFiles:filenames];
}

- (void)open:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setTitle:NSLocalizedString(@"Update", @"Title of the open panel")];
    [panel setPrompt:NSLocalizedString(@"Update", @"Button of the open panel")];
    [panel setAllowsMultipleSelection:YES];
    [panel setCanChooseDirectories:NO];
    [NSApp activateIgnoringOtherApps:YES];
    NSArray *types = [AURequest chosenFileTypes];
    if ([panel runModalForDirectory:nil file:nil types:types] == NSOKButton) {
        [self updateFiles:[panel filenames]];
    }
}

- (NSString *)helperPath
{
    return [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"zsync2-update"];
}

- (void)updateFiles:(NSArray *)paths
{
    _receivedFiles = YES;
    for (NSString *path in paths) {
        NSString *absolute = [path isAbsolutePath] ? path
            : [[[NSFileManager defaultManager] currentDirectoryPath]
                   stringByAppendingPathComponent:path];
        NSError *error = nil;
        AURequest *request = [AURequest requestForPath:[absolute stringByStandardizingPath]
                                                 error:&error];
        if (request == nil) {
            AURunAlert([error localizedDescription], [error localizedRecoverySuggestion], absolute,
                       @[ NSLocalizedString(@"OK", @"") ]);
            continue;
        }
        [self startRequest:request];
    }
    /* Nothing could be started. */
    if (_launched) {
        [self performSelector:@selector(quitIfDone) withObject:nil afterDelay:0.0];
    }
}

- (void)startRequest:(AURequest *)request
{
    for (AUUpdateController *running in _controllers) {
        if ([[[running request] path] isEqualToString:[request path]]) {
            [running showProgress];
            return;
        }
    }
    AUUpdateController *controller = [[AUUpdateController alloc] initWithRequest:request
                                                                      helperPath:[self helperPath]
                                                                   logController:_log];
    [controller setDelegate:self];
    [_controllers addObject:controller];
    [controller start];
}

- (void)updateControllerDidFinish:(AUUpdateController *)controller
{
    [_controllers removeObject:controller];
    [self performSelector:@selector(quitIfDone) withObject:nil afterDelay:0.5];
}

- (void)updateController:(AUUpdateController *)controller didAskToRetry:(AURequest *)request
{
    [_controllers removeObject:controller];
    NSError *error = nil;
    AURequest *again = [AURequest requestForPath:[request path] error:&error];
    if (again == nil) {
        AURunAlert([error localizedDescription], [error localizedRecoverySuggestion], [request path],
                   @[ NSLocalizedString(@"OK", @"") ]);
        [self performSelector:@selector(quitIfDone) withObject:nil afterDelay:0.0];
        return;
    }
    [self startRequest:again];
}

- (void)updateControllerDidAskForLog:(AUUpdateController *)controller
{
    [self showLog:nil];
}

- (void)showLog:(id)sender
{
    _stayForLog = YES;
    [[_log window] makeKeyAndOrderFront:nil];
}

- (void)logClosed:(NSNotification *)notification
{
    _stayForLog = NO;
    [self performSelector:@selector(quitIfDone) withObject:nil afterDelay:0.0];
}

- (void)showProgress:(id)sender
{
    [[_controllers lastObject] showProgress];
}

/* Terminating from an idle pass of the run loop, after the alert has fully
   gone, as Build does. */
- (void)quitIfDone
{
    if ([_controllers count] == 0 && !_stayForLog && [NSApp modalWindow] == nil) {
        [NSApp terminate:nil];
    }
}

@end
