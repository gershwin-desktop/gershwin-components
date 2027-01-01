/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTApplication.h"
#import "BTLinuxLayer.h"
#import "BTDownloadMark.h"
#import "BTInstallation.h"
#import "BTProgramEnd.h"

@implementation BTApplication

- (id)initWithCommandLine:(BTCommandLine *)commandLine
{
    self = [super init];
    if (self != nil) {
        _commandLine = [commandLine retain];
        _tasks = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_list setDelegate:nil];
    [_list release];
    [_preferences setDelegate:nil];
    [_preferences release];
    for (BTTaskController *task in _tasks) {
        [task setDelegate:nil];
    }
    [_tasks release];
    [_commandLine release];
    [super dealloc];
}

#pragma mark - Menu

static NSMenu *addMenu(NSMenu *mainMenu, NSString *title)
{
    id<NSMenuItem> item = [mainMenu addItemWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:title] autorelease];
    [mainMenu setSubmenu:menu forItem:item];
    return menu;
}

static void addItem(NSMenu *menu, NSString *title, SEL action, NSString *key)
{
    [menu addItemWithTitle:title action:action keyEquivalent:key];
}

- (void)makeMenu
{
    NSString *name = [[NSProcessInfo processInfo] processName];
    NSMenu *mainMenu = [[[NSMenu alloc] initWithTitle:name] autorelease];

    NSMenu *menu = addMenu(mainMenu, name);
    addItem(menu, [NSString stringWithFormat:NSLocalizedString(@"About %@", @"Menu item with the application"), name],
            @selector(orderFrontStandardAboutPanel:), @"");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, NSLocalizedString(@"Preferences...", @"Menu item"), @selector(showPreferences:), @",");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, NSLocalizedString(@"End All Windows Programs...", @"Menu item"), @selector(endAllPrograms:), @"");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, [NSString stringWithFormat:NSLocalizedString(@"Hide %@", @"Menu item with the application"), name],
            @selector(hide:), @"h");
    addItem(menu, NSLocalizedString(@"Hide Others", @"Menu item"), @selector(hideOtherApplications:), @"");
    addItem(menu, NSLocalizedString(@"Show All", @"Menu item"), @selector(unhideAllApplications:), @"");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, [NSString stringWithFormat:NSLocalizedString(@"Quit %@", @"Menu item with the application"), name],
            @selector(terminate:), @"q");

    menu = addMenu(mainMenu, NSLocalizedString(@"File", @"Menu title"));
    addItem(menu, NSLocalizedString(@"Open...", @"Menu item"), @selector(openDocument:), @"o");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, NSLocalizedString(@"Close", @"Menu item"), @selector(performClose:), @"w");

    menu = addMenu(mainMenu, NSLocalizedString(@"Edit", @"Menu title"));
    addItem(menu, NSLocalizedString(@"Undo", @"Menu item"), @selector(undo:), @"z");
    addItem(menu, NSLocalizedString(@"Redo", @"Menu item"), @selector(redo:), @"Z");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, NSLocalizedString(@"Cut", @"Menu item"), @selector(cut:), @"x");
    addItem(menu, NSLocalizedString(@"Copy", @"Menu item"), @selector(copy:), @"c");
    addItem(menu, NSLocalizedString(@"Paste", @"Menu item"), @selector(paste:), @"v");
    addItem(menu, NSLocalizedString(@"Select All", @"Menu item"), @selector(selectAll:), @"a");

    menu = addMenu(mainMenu, NSLocalizedString(@"Window", @"Menu title"));
    addItem(menu, NSLocalizedString(@"Minimize", @"Menu item"), @selector(performMiniaturize:), @"m");
    addItem(menu, NSLocalizedString(@"Zoom", @"Menu item"), @selector(performZoom:), @"");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, NSLocalizedString(@"Programs", @"Menu item, opens the list"), @selector(showList:), @"");
    addItem(menu, NSLocalizedString(@"Progress", @"Menu item"), @selector(showProgress:), @"");
    addItem(menu, NSLocalizedString(@"Installation Log", @"Menu item"), @selector(showLog:), @"l");
    [menu addItem:[NSMenuItem separatorItem]];
    addItem(menu, NSLocalizedString(@"Bring All to Front", @"Menu item"), @selector(arrangeInFront:), @"");
    [NSApp setWindowsMenu:menu];

    [NSApp setMainMenu:mainMenu];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if ([item action] == @selector(showProgress:) || [item action] == @selector(showLog:)) {
        return [_tasks count] > 0;
    }
    return YES;
}

- (void)showList:(id)sender
{
    (void)sender;
    if (_list == nil) {
        _list = [[BTListController alloc] initWithSizeFinder:^BTDownloadSize *(BTCatalogEntry *entry) {
            BTCatalogStore *store = [[[BTCatalogStore alloc] initWithDirectory:[BTCatalogStore defaultDirectory]]
                autorelease];
            return [BTTask downloadSizeOfEntry:entry fromList:store];
        }];
        [_list setFailedIdentifiers:[BTTask failedIdentifiers]];
        [_list setDelegate:self];
    }
    _isListOpen = YES;
    [_list showWindow];
}

- (void)showPreferences:(id)sender
{
    (void)sender;
    if (_preferences == nil) {
        _preferences = [[BTPreferencesController alloc] init];
        [_preferences setDelegate:self];
    }
    _isPreferencesOpen = YES;
    [_preferences showWindow];
}

- (void)preferencesControllerDidClose:(BTPreferencesController *)controller
{
    (void)controller;
    _isPreferencesOpen = NO;
    /* The list shows what a program downloads, which depends on them. */
    [_list forgetSizes];
    [self quitWhenIdle];
}

- (void)endAllPrograms:(id)sender
{
    (void)sender;
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    if (![BTProgramEnd isAnythingRunning]) {
        [alert setMessageText:NSLocalizedString(@"No Windows program is running.", @"Message")];
        [alert runModal];
        return;
    }
    NSArray *names = [BTProgramEnd programNames];
    NSString *running = [names count] == 0
        ? NSLocalizedString(@"Only background parts of Windows programs are still running.", @"In a question")
        : [NSString stringWithFormat:NSLocalizedString(@"Running now: %@.", @"In a question, with a list of programs"),
              [names componentsJoinedByString:@", "]];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert setMessageText:NSLocalizedString(@"End all Windows programs at once?", @"Question")];
    [alert setInformativeText:[running stringByAppendingFormat:@"\n\n%@", NSLocalizedString(
        @"They cannot save anything, so unsaved work in them is lost. Programs that Bottler did not start "
        @"end too.", @"Warning")]];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Button")];
    [alert addButtonWithTitle:NSLocalizedString(@"End All", @"Button")];
    if ([alert runModal] != NSAlertSecondButtonReturn) {
        return;
    }
    NSArray *left = [BTProgramEnd endAll];
    if ([left count] > 0) {
        alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:NSLocalizedString(@"Some programs could not be ended.", @"Error")];
        [alert setInformativeText:[left componentsJoinedByString:@"\n"]];
        [alert runModal];
    }
}

- (void)showProgress:(id)sender
{
    (void)sender;
    [[NSArray arrayWithArray:_tasks] makeObjectsPerformSelector:@selector(showProgress)];
}

- (void)showLog:(id)sender
{
    (void)sender;
    [[_tasks lastObject] showLog];
}

- (void)openDocument:(id)sender
{
    (void)sender;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setTitle:NSLocalizedString(@"Open a Windows program", @"Title of the open panel")];
    [panel setPrompt:NSLocalizedString(@"Program:", @"Before the name in the open panel")];
    [panel setCanChooseDirectories:YES];
    [panel setAllowsMultipleSelection:NO];
    if ([panel runModalForTypes:[BTInstallation fileExtensions]] == NSOKButton) {
        [self openPath:[panel filename]];
    }
}

#pragma mark - Tasks

- (void)startTask:(BTTask *)task launch:(BOOL)launch installsMissing:(BOOL)installsMissing
{
    /* Only the system can set that up, so nothing is tried without it. */
    NSString *problem = BTLinuxLayerProblem();
    if (problem != nil) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setAlertStyle:NSCriticalAlertStyle];
        [alert setMessageText:NSLocalizedString(@"Windows programs cannot be used now.", @"Error")];
        [alert setInformativeText:problem];
        [alert runModal];
        [self quitWhenIdle];
        return;
    }
    BTTaskController *controller = [[[BTTaskController alloc] initWithTask:task] autorelease];
    [controller setDelegate:self];
    [controller setLaunchesWhenReady:launch];
    [controller setInstallsMissing:installsMissing];
    [_tasks addObject:controller];
    [controller start];
}

/* Two of the same would fight for one place in Applications. */
- (BOOL)isBusyWithPath:(NSString *)path identifier:(NSString *)identifier
{
    for (BTTaskController *controller in _tasks) {
        if ([[[controller task] path] isEqual:path]
            || [[[controller task] catalogIdentifier] isEqual:identifier]) {
            [controller showProgress];
            return YES;
        }
    }
    return NO;
}

/* YES when the file may be used although it came from the Internet. */
- (BOOL)allowsFileAtPath:(NSString *)path
{
    NSString *address = [BTDownloadMark addressOfFileAtPath:path];
    if (address == nil) {
        return YES;
    }
    NSString *site = [BTDownloadMark siteOfAddress:address];
    NSString *text = site != nil
        ? [NSString stringWithFormat:NSLocalizedString(
            @"It was downloaded from %@. Programs can harm your files, so open it only if you trust that site.",
            @"Warning with a web site"), site]
        : NSLocalizedString(
            @"It was downloaded from the Internet. Programs can harm your files, so open it only if you trust it.",
            @"Warning");
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert setMessageText:[NSString stringWithFormat:
        NSLocalizedString(@"Open \"%@\"?", @"Question with a file name"), [path lastPathComponent]]];
    [alert setInformativeText:text];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Button")];
    [alert addButtonWithTitle:NSLocalizedString(@"Open", @"Button")];
    return [alert runModal] == NSAlertSecondButtonReturn;
}

- (void)startTaskWithPath:(BTTask *)task launch:(BOOL)launch installsMissing:(BOOL)installsMissing
{
    if ([self allowsFileAtPath:[task path]]) {
        [self startTask:task launch:launch installsMissing:installsMissing];
    } else {
        [self quitWhenIdle];
    }
}

- (void)openPath:(NSString *)path
{
    if (![self isBusyWithPath:path identifier:nil]) {
        [self startTaskWithPath:[[[BTTask alloc] initWithPath:path] autorelease] launch:NO installsMissing:NO];
    }
}

- (void)quitWhenIdle
{
    if ([_tasks count] == 0 && !_isListOpen && !_isPreferencesOpen && !_isQuitting) {
        /* Not from within the action of a window that is about to go. */
        [NSApp performSelector:@selector(terminate:) withObject:nil afterDelay:0.0];
    }
}

- (void)launchApplicationAtPath:(NSString *)path
{
    if (![[NSWorkspace sharedWorkspace] launchApplication:path]) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"\"%@\" could not be opened.",
            @"Error with an application"), [[path lastPathComponent] stringByDeletingPathExtension]]];
        [alert setInformativeText:NSLocalizedString(@"It is in your Applications folder. Try to open it there.",
            @"Error")];
        [alert runModal];
    }
    [self quitWhenIdle];
}

- (void)taskController:(BTTaskController *)controller didFinishWithPath:(NSString *)path launch:(BOOL)launch
{
    [[controller retain] autorelease];
    [_tasks removeObject:controller];
    [_list forgetSizes];
    if (_isQuitting) {
        if ([_tasks count] == 0) {
            [NSApp replyToApplicationShouldTerminate:YES];
        }
        return;
    }
    if (path != nil && launch) {
        /* A step of its own: the task ends in a timer of several modes, and the
           run loop of an alert would let that timer fire a second time. */
        [self performSelector:@selector(launchApplicationAtPath:) withObject:path afterDelay:0];
    } else {
        [self quitWhenIdle];
    }
}

#pragma mark - List

- (void)listController:(BTListController *)controller install:(BTCatalogEntry *)entry
{
    (void)controller;
    NSString *identifier = [entry identifier];
    if (![self isBusyWithPath:nil identifier:identifier]) {
        [self startTask:[[[BTTask alloc] initWithCatalogIdentifier:identifier] autorelease] launch:NO installsMissing:NO];
    }
}

- (void)listControllerOpenFile:(BTListController *)controller
{
    (void)controller;
    [self openDocument:nil];
}

- (void)listControllerDidClose:(BTListController *)controller
{
    (void)controller;
    _isListOpen = NO;
    [self quitWhenIdle];
}

#pragma mark - Application

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    [self makeMenu];
}

- (BOOL)application:(NSApplication *)application openFile:(NSString *)path
{
    (void)application;
    [self openPath:path];
    return YES;
}

/* Called when nothing was opened: at launch, and again from the desktop. */
- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)application
{
    (void)application;
    return NO;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    BTTask *task = [_commandLine task];
    if ([task path] != nil) {
        [self startTaskWithPath:task launch:[_commandLine startsProgram]
                installsMissing:[_commandLine installsMissing]];
    } else if (task != nil) {
        [self startTask:task launch:[_commandLine startsProgram] installsMissing:[_commandLine installsMissing]];
    } else if (![_commandLine isOpenedWithFile]) {
        [self showList:nil];
    }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)hasVisibleWindows
{
    (void)application;
    if (!hasVisibleWindows && [_tasks count] == 0) {
        [self showList:nil];
    } else if (!hasVisibleWindows) {
        [self showProgress:nil];
    }
    return NO;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)application
{
    (void)application;
    if ([_tasks count] == 0) {
        return NSTerminateNow;
    }
    /* Each tells when its unfinished application is gone. */
    _isQuitting = YES;
    [[NSArray arrayWithArray:_tasks] makeObjectsPerformSelector:@selector(cancel)];
    return NSTerminateLater;
}

@end
