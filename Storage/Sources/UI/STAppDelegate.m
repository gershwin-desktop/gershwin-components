/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STAppDelegate.h"
#import "STFormat.h"
#import "STAppearance.h"
#import "STWindowController.h"

@implementation STAppDelegate {
    STWindowController *_controller;
    NSPanel *_help;
    NSString *_pendingPath;
}

static NSMenuItem *addItem(NSMenu *menu, NSString *title, SEL action, NSString *key, id target)
{
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:key ?: @""];
    [item setTarget:target];
    return item;
}

static NSMenu *addSubmenu(NSMenu *bar, NSString *title)
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    NSMenuItem *item = (NSMenuItem *)[bar addItemWithTitle:title action:NULL keyEquivalent:@""];
    [bar setSubmenu:menu forItem:item];
    return menu;
}

- (void)buildMenus
{
    STWindowController *c = _controller;
    NSMenu *bar = [[NSMenu alloc] initWithTitle:@"Storage"];

    NSMenu *app = addSubmenu(bar, @"Storage");
    addItem(app, NSLocalizedString(@"About Storage", @"menu"), @selector(orderFrontStandardAboutPanel:), nil, nil);
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, NSLocalizedString(@"Hide Storage", @"menu"), @selector(hide:), @"h", nil);
    addItem(app, NSLocalizedString(@"Hide Others", @"menu"), @selector(hideOtherApplications:), nil, nil);
    addItem(app, NSLocalizedString(@"Show All", @"menu"), @selector(unhideAllApplications:), nil, nil);
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, NSLocalizedString(@"Quit Storage", @"menu"), @selector(terminate:), @"q", nil);

    NSMenu *file = addSubmenu(bar, NSLocalizedString(@"File", @"menu"));
    NSMenuItem *item = addItem(file, NSLocalizedString(@"Scan Home Folder", @"menu"), @selector(scanHomeFolder:), @"H", c);
    addItem(file, NSLocalizedString(@"Choose Folder...", @"menu"), @selector(chooseFolder:), @"o", c);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Show in Workspace", @"menu"), @selector(showInWorkspace:), @"R", c);
    /* Command-Delete, spelled as Workspace spells it: the Delete key
     * arrives as the DEL character. */
    item = addItem(file, NSLocalizedString(@"Move to Trash", @"menu"), @selector(moveToTrash:),
                   [NSString stringWithFormat:@"%C", (unichar)NSDeleteCharacter], c);
    [item setKeyEquivalentModifierMask:NSCommandKeyMask];
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Close Window", @"menu"), @selector(performClose:), @"w", nil);

    NSMenu *edit = addSubmenu(bar, NSLocalizedString(@"Edit", @"menu"));
    addItem(edit, NSLocalizedString(@"Undo", @"menu"), @selector(undo:), @"z", nil);
    [edit addItem:[NSMenuItem separatorItem]];
    addItem(edit, NSLocalizedString(@"Cut", @"menu"), @selector(cut:), @"x", nil);
    addItem(edit, NSLocalizedString(@"Copy", @"menu"), @selector(copy:), @"c", nil);
    addItem(edit, NSLocalizedString(@"Paste", @"menu"), @selector(paste:), @"v", nil);
    addItem(edit, NSLocalizedString(@"Select All", @"menu"), @selector(selectAll:), @"a", nil);

    NSMenu *view = addSubmenu(bar, NSLocalizedString(@"View", @"menu"));
    addItem(view, NSLocalizedString(@"All Disks", @"menu"), @selector(showDisks:), @"D", c);
    [view addItem:[NSMenuItem separatorItem]];
    item = addItem(view, NSLocalizedString(@"Enclosing Folder", @"menu"), @selector(enclosingFolder:),
                   [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey], c);
    [item setKeyEquivalentModifierMask:NSCommandKeyMask];
    item = addItem(view, NSLocalizedString(@"Open Folder", @"menu"), @selector(openSelection:),
                   [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey], c);
    [item setKeyEquivalentModifierMask:NSCommandKeyMask];
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, NSLocalizedString(@"Rescan", @"menu"), @selector(rescan:), @"r", c);
    addItem(view, NSLocalizedString(@"Stop Scan", @"menu"), @selector(stopScan:), @".", c);

    NSMenu *window = addSubmenu(bar, NSLocalizedString(@"Window", @"menu"));
    addItem(window, NSLocalizedString(@"Minimize", @"menu"), @selector(performMiniaturize:), @"m", nil);
    addItem(window, NSLocalizedString(@"Zoom", @"menu"), @selector(performZoom:), nil, nil);
    [window addItem:[NSMenuItem separatorItem]];
    addItem(window, NSLocalizedString(@"Storage", @"menu: the main window"), @selector(showMainWindow:), @"1", self);
    [window addItem:[NSMenuItem separatorItem]];
    addItem(window, NSLocalizedString(@"Bring All to Front", @"menu"), @selector(arrangeInFront:), nil, nil);
    [NSApp setWindowsMenu:window];

    NSMenu *help = addSubmenu(bar, NSLocalizedString(@"Help", @"menu"));
    addItem(help, NSLocalizedString(@"Storage Help", @"menu"), @selector(showStorageHelp:), @"?", self);

    [NSApp setMainMenu:bar];
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    _controller = [[STWindowController alloc] init];
    [self buildMenus];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    [_controller showWindow];
    /* a folder named on the command line is scanned right away */
    NSArray *args = [[NSProcessInfo processInfo] arguments];
    NSString *path = _pendingPath;
    NSUInteger i;
    for (i = 1; path == nil && i < [args count]; i++) {
        if ([args[i] hasPrefix:@"-"]) {
            i++; /* "-Key value" sets a default for this run */
            continue;
        }
        path = args[i];
    }
    if (path != nil) {
        [self scanFolder:path];
    }
}

/* A folder from the command line or another program: "." and relative
 * names are taken from where Storage runs, so the title names the
 * folder itself. */
- (void)scanFolder:(NSString *)path
{
    path = STAbsolutePath(path, [[NSFileManager defaultManager] currentDirectoryPath]);
    [_controller scanPath:path title:STTitleForFolder(path)];
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)file
{
    if (_controller == nil || ![[_controller window] isVisible]) {
        _pendingPath = [file copy];
    } else {
        [self scanFolder:file];
    }
    return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return YES;
}

- (void)showMainWindow:(id)sender
{
    [_controller showWindow];
}

// Not -showHelp:, which NSApplication answers itself before its delegate
- (void)showStorageHelp:(id)sender
{
    if (_help == nil) {
        NSRect frame = NSMakeRect(0, 0, METRICS_WIN_MIN_WIDTH, METRICS_WIN_MIN_WIDTH * 0.9f);
        _help = [[NSPanel alloc] initWithContentRect:frame
                                           styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
        [_help setTitle:NSLocalizedString(@"Storage Help", @"window title")];
        [_help setReleasedWhenClosed:NO];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[_help contentView] bounds]];
        [scroll setHasVerticalScroller:YES];
        [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        NSTextView *text = [[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]];
        [text setEditable:NO];
        [text setAutoresizingMask:NSViewWidthSizable];
        [text setTextContainerInset:NSMakeSize(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_TOP_MARGIN)];
        [text setFont:METRICS_FONT_SYSTEM_REGULAR_13];
        [text setString:NSLocalizedString(@"HelpText", @"the help window's text")];
        [scroll setDocumentView:text];
        [_help setContentView:scroll];
        [_help center];
    }
    [_help makeKeyAndOrderFront:nil];
}

@end
