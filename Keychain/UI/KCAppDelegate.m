/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "KCAppDelegate.h"
#import "KCKeychainWindowController.h"
#import "KCPasswordPanel.h"
#import "KCDBusConnection.h"
#import "KCKeyring.h"

/* Set by the D-Bus activation file: the service was started because a
 * client needs it, so the app runs without opening its window. */
static NSString * const kServiceLaunchDefault = @"KCServiceLaunch";

@implementation KCAppDelegate
{
  KCKeyring *_keyring;
  KCDBusConnection *_bus;
  KCSecretService *_service;
  KCKeychainWindowController *_windowController;
}

static void KCAddItem(NSMenu *menu, NSString *title, SEL action, NSString *key)
{
  [menu addItemWithTitle: title action: action keyEquivalent: key];
}

static NSMenu *KCSubmenu(NSMenu *main, NSString *title)
{
  id<NSMenuItem> item = [main addItemWithTitle: title action: NULL keyEquivalent: @""];
  NSMenu *menu = [[NSMenu alloc] initWithTitle: title];
  [main setSubmenu: menu forItem: item];
  return menu;
}

- (void) buildMenu
{
  NSMenu *main = [[NSMenu alloc] initWithTitle: @"Keychain"];
  NSMenu *m;

  m = KCSubmenu(main, @"Keychain");
  KCAddItem(m, NSLocalizedString(@"About Keychain", nil), @selector(orderFrontStandardAboutPanel:), @"");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Hide Keychain", nil), @selector(hide:), @"h");
  KCAddItem(m, NSLocalizedString(@"Hide Others", nil), @selector(hideOtherApplications:), @"");
  KCAddItem(m, NSLocalizedString(@"Show All", nil), @selector(unhideAllApplications:), @"");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Quit Keychain", nil), @selector(terminate:), @"q");

  m = KCSubmenu(main, NSLocalizedString(@"File", nil));
  KCAddItem(m, NSLocalizedString(@"New Password Item...", nil), @selector(newItem:), @"n");
  KCAddItem(m, NSLocalizedString(@"New Keychain...", nil), @selector(newKeychain:), @"N");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Get Info", nil), @selector(showInspector:), @"i");
  KCAddItem(m, NSLocalizedString(@"Delete Item", nil), @selector(deleteItem:), @"");
  KCAddItem(m, NSLocalizedString(@"Delete Keychain...", nil), @selector(deleteKeychain:), @"");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Close Window", nil), @selector(performClose:), @"w");

  m = KCSubmenu(main, NSLocalizedString(@"Edit", nil));
  KCAddItem(m, NSLocalizedString(@"Cut", nil), @selector(cut:), @"x");
  KCAddItem(m, NSLocalizedString(@"Copy", nil), @selector(copy:), @"c");
  KCAddItem(m, NSLocalizedString(@"Paste", nil), @selector(paste:), @"v");
  KCAddItem(m, NSLocalizedString(@"Select All", nil), @selector(selectAll:), @"a");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Copy Password to Clipboard", nil), @selector(copyPassword:), @"C");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Find", nil), @selector(performFindPanelAction:), @"f");

  m = KCSubmenu(main, NSLocalizedString(@"Keychains", nil));
  KCAddItem(m, NSLocalizedString(@"Unlock Keychain", nil), @selector(toggleLock:), @"l");
  KCAddItem(m, NSLocalizedString(@"Lock All Keychains", nil), @selector(lockAll:), @"L");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Make Keychain Default", nil), @selector(makeDefault:), @"");

  m = KCSubmenu(main, NSLocalizedString(@"Window", nil));
  KCAddItem(m, NSLocalizedString(@"Keychain", nil), @selector(showKeychainWindow:), @"1");
  [m addItem: [NSMenuItem separatorItem]];
  KCAddItem(m, NSLocalizedString(@"Minimize", nil), @selector(performMiniaturize:), @"m");
  KCAddItem(m, NSLocalizedString(@"Zoom", nil), @selector(performZoom:), @"");
  [NSApp setWindowsMenu: m];

  [NSApp setMainMenu: main];
}

/* Nothing here can be worked around: without its keyrings or its bus
 * name the app would silently lose or split the user's credentials. */
- (void) failWithTitle: (NSString *)title error: (NSError *)error
{
  NSLog(@"Keychain: %@: %@", title, [error localizedDescription]);
  NSRunAlertPanel(title, @"%@", NSLocalizedString(@"Quit", nil), nil, nil, [error localizedDescription]);
  exit(EXIT_FAILURE);
}

- (void) applicationWillFinishLaunching: (NSNotification *)n
{
  [self buildMenu];
}

- (void) applicationDidFinishLaunching: (NSNotification *)n
{
  NSError *error = nil;

  _keyring = [[KCKeyring alloc] initWithDirectory: [KCKeyring defaultDirectory]];
  if (![_keyring load: &error])
    [self failWithTitle: NSLocalizedString(@"The keychains could not be read", nil) error: error];

  _bus = [[KCDBusConnection alloc] initWithSessionBus: &error
    runLoopModes: [NSArray arrayWithObjects: NSDefaultRunLoopMode,
                    NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode, nil]];
  if (_bus == nil)
    [self failWithTitle: NSLocalizedString(@"No session bus", nil) error: error];
  _service = [[KCSecretService alloc] initWithKeyring: _keyring connection: _bus
                                            requester: self];
  if (![_service start: &error])
    [self failWithTitle: NSLocalizedString(@"Keychain cannot provide the Secret Service", nil) error: error];

  _windowController = [[KCKeychainWindowController alloc] initWithKeyring: _keyring];
  if (![[NSUserDefaults standardUserDefaults] boolForKey: kServiceLaunchDefault])
    [self showKeychainWindow: nil];
}

- (BOOL) applicationShouldTerminateAfterLastWindowClosed: (NSApplication *)app
{
  /* Applications keep talking to the service after the window is closed. */
  return NO;
}

- (BOOL) applicationShouldHandleReopen: (NSApplication *)app hasVisibleWindows: (BOOL)flag
{
  [self showKeychainWindow: nil];
  return YES;
}

- (IBAction) showKeychainWindow: (id)sender
{
  [_windowController showWindow: sender];
  [[_windowController window] makeKeyAndOrderFront: sender];
}

#pragma mark Actions of the keychain window

/* The keychain commands must work while the Item Info or another panel is
 * the key window, whose responder chain ends at this delegate without
 * passing the keychain window's controller. */
static BOOL KCIsKeychainAction(SEL sel)
{
  static NSSet *names = nil;

  if (names == nil)
    names = [NSSet setWithObjects: @"toggleLock:", @"lockAll:", @"newItem:",
      @"deleteItem:", @"newKeychain:", @"deleteKeychain:", @"makeDefault:",
      @"showInspector:", @"copyPassword:", @"validateMenuItem:", nil];
  return [names containsObject: NSStringFromSelector(sel)];
}

- (BOOL) respondsToSelector: (SEL)sel
{
  if (KCIsKeychainAction(sel) && _windowController != nil)
    return YES;
  return [super respondsToSelector: sel];
}

- (id) forwardingTargetForSelector: (SEL)sel
{
  return KCIsKeychainAction(sel) ? _windowController : nil;
}

#pragma mark KCPasswordRequester

- (id) requestPasswordWithTitle: (NSString *)title
                        message: (NSString *)message
                    newPassword: (BOOL)isNew
                      validator: (NSString *(^)(NSString *password))validator
                     completion: (void (^)(BOOL accepted))completion
{
  KCPasswordPanel *panel = [[KCPasswordPanel alloc]
    initWithTitle: title message: message newPassword: isNew askName: NO
        validator: ^NSString *(KCPasswordPanel *p) { return validator([p password]); }
       completion: completion];
  [panel show];
  return panel;
}

- (void) cancelPasswordRequest: (id)request
{
  [(KCPasswordPanel *)request close];
}

@end
