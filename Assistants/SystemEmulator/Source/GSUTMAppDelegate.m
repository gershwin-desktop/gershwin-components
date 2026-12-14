#import "GSUTMAppDelegate.h"
#import "GSUTMMainWindowController.h"
#import "GSUTMAssistant.h"

@implementation GSUTMAppDelegate

@synthesize pendingOpenPath = _pendingOpenPath;

- (void)setupMainMenu
{
    /* GNUstep's menu organizer looks the application menu up by the
     * application's name and adds a second, empty one when the titles
     * differ, so the main menu and its first item carry that name. */
    NSString *appName = [[[NSBundle mainBundle] localizedInfoDictionary]
                            objectForKey:@"ApplicationName"];
    if (appName == nil) {
        appName = [[NSProcessInfo processInfo] processName];
    }
    _mainMenu = [[NSMenu alloc] initWithTitle:appName];
    NSMenuItem *item;
    NSMenu *submenu;

    /* ==== Application ==== */
    item = [[NSMenuItem alloc] initWithTitle:appName action:NULL keyEquivalent:@""];
    submenu = [[NSMenu alloc] initWithTitle:appName];
    [item setSubmenu:submenu];
    [_mainMenu addItem:item];

    item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:NSLocalizedString(@"About %@", nil), appName]
                                      action:@selector(showAboutPanel:) keyEquivalent:@""];
    [item setTarget:self]; [submenu addItem:item];
    [submenu addItem:[NSMenuItem separatorItem]];
    item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Hide %@", nil), appName]
                                      action:@selector(hide:) keyEquivalent:@"h"];
    [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Hide Others", nil)
                                      action:@selector(hideOtherApplications:) keyEquivalent:@"h"];
    [item setKeyEquivalentModifierMask:(NSCommandKeyMask | NSAlternateKeyMask)];
    [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Show All", nil)
                                      action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [submenu addItem:item];
    [submenu addItem:[NSMenuItem separatorItem]];
    item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", nil), appName]
                                      action:@selector(terminate:) keyEquivalent:@"q"];
    [submenu addItem:item];

    /* ==== File ==== */
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"File", nil) action:NULL keyEquivalent:@""];
    submenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"File", nil)];
    [item setSubmenu:submenu];
    [_mainMenu addItem:item];

    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"New Virtual Machine...", nil) action:@selector(newVM:) keyEquivalent:@"n"];
    [item setTarget:self]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Open...", nil) action:@selector(openVM:) keyEquivalent:@"o"];
    [item setTarget:self]; [submenu addItem:item];
    [submenu addItem:[NSMenuItem separatorItem]];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Save", nil) action:@selector(saveVM:) keyEquivalent:@"s"];
    [item setTarget:self]; [submenu addItem:item];

    /* ==== Edit ==== */
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Edit", nil) action:NULL keyEquivalent:@""];
    submenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Edit", nil)];
    [item setSubmenu:submenu];
    [_mainMenu addItem:item];

    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Cut", nil) action:@selector(cut:) keyEquivalent:@"x"]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Copy", nil) action:@selector(copy:) keyEquivalent:@"c"]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Paste", nil) action:@selector(paste:) keyEquivalent:@"v"]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Select All", nil) action:@selector(selectAll:) keyEquivalent:@"a"]; [submenu addItem:item];

    /* ==== VM ==== */
    item = [[NSMenuItem alloc] initWithTitle:@"VM" action:NULL keyEquivalent:@""];
    submenu = [[NSMenu alloc] initWithTitle:@"VM"];
    [item setSubmenu:submenu];
    [_mainMenu addItem:item];

    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Start", nil) action:@selector(startVM:) keyEquivalent:@""];
    [item setTarget:self]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Stop", nil) action:@selector(stopVM:) keyEquivalent:@""];
    [item setTarget:self]; [submenu addItem:item];
    [submenu addItem:[NSMenuItem separatorItem]];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Console", nil) action:@selector(openConsole:) keyEquivalent:@""];
    [item setTarget:self]; [submenu addItem:item];

    /* ==== Window ==== */
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Window", nil) action:NULL keyEquivalent:@""];
    submenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Window", nil)];
    [item setSubmenu:submenu];
    [_mainMenu addItem:item];

    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Minimize", nil) action:@selector(performMiniaturize:) keyEquivalent:@"m"]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Zoom", nil) action:@selector(performZoom:) keyEquivalent:@""]; [submenu addItem:item];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Close", nil) action:@selector(performClose:) keyEquivalent:@"w"]; [submenu addItem:item];
    [submenu addItem:[NSMenuItem separatorItem]];
    item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Bring All to Front", nil) action:@selector(arrangeInFront:) keyEquivalent:@""]; [submenu addItem:item];
    [NSApp setWindowsMenu:submenu];

    [NSApp setMainMenu:_mainMenu];
    [_mainMenu performSelector:@selector(menuChanged)];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"NSMacintoshMenuDidChangeNotification" object:_mainMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    NSLog(@"APP: didFinishLaunching");
    [self setupMainMenu];
    _mainController = [[GSUTMMainWindowController alloc] init];
    [_mainController showWindow:nil];

    /* Handle path passed via CLI (from application:openFile:) */
    if (_pendingOpenPath) {
        NSURL *url = [NSURL fileURLWithPath:_pendingOpenPath];
        if ([[NSFileManager defaultManager] fileExistsAtPath:[url path]]) {
            [_mainController loadConfigFromURL:url];
            [_mainController startVM];
        }
        [_pendingOpenPath release];
        _pendingOpenPath = nil;
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

/* Quit, a termination signal and closing the main window all end here;
 * the running machine is stopped in applicationWillTerminate:. */
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    return NSTerminateNow;
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)filename
{
    [_pendingOpenPath release];
    _pendingOpenPath = [filename retain];
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    [_mainController cleanupVM];
}

- (IBAction)showAboutPanel:(id)sender
{
    [NSApp orderFrontStandardAboutPanel:sender];
}

- (IBAction)newVM:(id)sender
{
    _assistant = [[GSUTMAssistant alloc] initWithOwner:_mainController];
    [_assistant runNewVMAssistant];
}

- (IBAction)openVM:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setTitle:@"Open UTM Bundle or config.plist"];
    [panel setAllowsMultipleSelection:NO];
    [panel setCanChooseDirectories:YES];
    [panel setCanChooseFiles:YES];
    if ([panel runModal] == NSOKButton) {
        [_mainController loadConfigFromURL:[panel URL]];
    }
}

- (IBAction)saveVM:(id)sender
{
    [_mainController saveConfig];
}

- (IBAction)startVM:(id)sender
{
    [_mainController startVM];
}

- (IBAction)stopVM:(id)sender
{
    [_mainController stopVM];
}

- (IBAction)openConsole:(id)sender
{
    [_mainController openConsole:sender];
}

@end
