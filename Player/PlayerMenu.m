/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerMenu.h"

static NSString *functionKey(unichar key)
{
    return [NSString stringWithCharacters:&key length:1];
}

@implementation PlayerMenu

+ (NSMenuItem *)addItemTo:(NSMenu *)menu
                    title:(NSString *)title
                   action:(SEL)action
                      key:(NSString *)key
                   target:(id)target
{
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:key];
    [item setTarget:target];
    return item;
}

+ (NSMenu *)addSubmenu:(NSString *)title to:(NSMenu *)mainMenu
{
    NSMenuItem *holder = (NSMenuItem *)[mainMenu addItemWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:title] autorelease];
    [holder setSubmenu:menu];
    return menu;
}

+ (NSMenu *)mainMenuWithTarget:(id)target
{
    NSMenu *mainMenu = [[[NSMenu alloc] initWithTitle:@"Player"] autorelease];
    NSMenuItem *item;

    NSMenu *app = [self addSubmenu:@"Player" to:mainMenu];
    [self addItemTo:app title:NSLocalizedString(@"About Player", nil)
             action:@selector(orderFrontStandardAboutPanel:) key:@"" target:nil];
    [app addItem:[NSMenuItem separatorItem]];
    [self addItemTo:app title:NSLocalizedString(@"Preferences...", nil)
             action:@selector(openPreferences:) key:@"," target:target];
    [app addItem:[NSMenuItem separatorItem]];
    [self addItemTo:app title:NSLocalizedString(@"Hide Player", nil) action:@selector(hide:) key:@"h" target:nil];
    item = [self addItemTo:app title:NSLocalizedString(@"Hide Others", nil)
                    action:@selector(hideOtherApplications:) key:@"h" target:nil];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [self addItemTo:app title:NSLocalizedString(@"Show All", nil)
             action:@selector(unhideAllApplications:) key:@"" target:nil];
    [app addItem:[NSMenuItem separatorItem]];
    [self addItemTo:app title:NSLocalizedString(@"Quit Player", nil) action:@selector(terminate:) key:@"q" target:nil];

    NSMenu *file = [self addSubmenu:NSLocalizedString(@"File", nil) to:mainMenu];
    [self addItemTo:file title:NSLocalizedString(@"Open...", nil) action:@selector(openFile:) key:@"o" target:target];
    [self addItemTo:file title:NSLocalizedString(@"Open URL...", nil) action:@selector(openURL:) key:@"u" target:target];

    // For the text fields: radio search and the URL dialog
    NSMenu *edit = [self addSubmenu:NSLocalizedString(@"Edit", nil) to:mainMenu];
    [self addItemTo:edit title:NSLocalizedString(@"Undo", nil) action:@selector(undo:) key:@"z" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Redo", nil) action:@selector(redo:) key:@"Z" target:nil];
    [edit addItem:[NSMenuItem separatorItem]];
    [self addItemTo:edit title:NSLocalizedString(@"Cut", nil) action:@selector(cut:) key:@"x" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Copy", nil) action:@selector(copy:) key:@"c" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Paste", nil) action:@selector(paste:) key:@"v" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Select All", nil) action:@selector(selectAll:) key:@"a" target:nil];

    // Space plays and pauses in the window itself: as a menu shortcut
    // without Command it would also fire while typing in a text field.
    NSMenu *playback = [self addSubmenu:NSLocalizedString(@"Playback", nil) to:mainMenu];
    [self addItemTo:playback title:NSLocalizedString(@"Play", nil) action:@selector(playPause:) key:@"" target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Stop", nil) action:@selector(stop:) key:@"." target:target];
    [playback addItem:[NSMenuItem separatorItem]];
    [self addItemTo:playback title:NSLocalizedString(@"Next Track", nil) action:@selector(nextTrack:)
                key:functionKey(NSRightArrowFunctionKey) target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Previous Track", nil) action:@selector(previousTrack:)
                key:functionKey(NSLeftArrowFunctionKey) target:target];
    [playback addItem:[NSMenuItem separatorItem]];
    [self addItemTo:playback title:NSLocalizedString(@"Increase Volume", nil) action:@selector(increaseVolume:)
                key:functionKey(NSUpArrowFunctionKey) target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Decrease Volume", nil) action:@selector(decreaseVolume:)
                key:functionKey(NSDownArrowFunctionKey) target:target];
    item = [self addItemTo:playback title:NSLocalizedString(@"Mute", nil) action:@selector(toggleMute:)
                       key:functionKey(NSDownArrowFunctionKey) target:target];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [playback addItem:[NSMenuItem separatorItem]];
    [self addItemTo:playback title:NSLocalizedString(@"Repeat", nil) action:@selector(toggleRepeat:) key:@"R" target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Shuffle", nil) action:@selector(toggleShuffle:) key:@"S" target:target];

    NSMenu *view = [self addSubmenu:NSLocalizedString(@"View", nil) to:mainMenu];
    [self addItemTo:view title:NSLocalizedString(@"Enter Full Screen", nil)
             action:@selector(toggleFullscreen:) key:@"f" target:target];

    NSMenu *radio = [self addSubmenu:NSLocalizedString(@"Radio", nil) to:mainMenu];
    [self addItemTo:radio title:NSLocalizedString(@"Internet Radio", nil)
             action:@selector(toggleRadioMode:) key:@"r" target:target];
    item = (NSMenuItem *)[NSMenuItem separatorItem];
    [item setTag:PlayerMenuStationListTag];
    [radio addItem:item];

    NSMenu *podcasts = [self addSubmenu:NSLocalizedString(@"Podcasts", nil) to:mainMenu];
    [self addItemTo:podcasts title:NSLocalizedString(@"Browse Podcasts", nil)
             action:@selector(toggleBrowsePodcasts:) key:@"p" target:target];
    item = (NSMenuItem *)[NSMenuItem separatorItem];
    [item setTag:PlayerMenuSubscriptionListTag];
    [podcasts addItem:item];

    NSMenu *window = [self addSubmenu:NSLocalizedString(@"Window", nil) to:mainMenu];
    [self addItemTo:window title:NSLocalizedString(@"Minimize", nil)
             action:@selector(performMiniaturize:) key:@"m" target:nil];
    [self addItemTo:window title:NSLocalizedString(@"Zoom", nil) action:@selector(performZoom:) key:@"" target:nil];
    [self addItemTo:window title:NSLocalizedString(@"Close", nil) action:@selector(performClose:) key:@"w" target:nil];
    [window addItem:[NSMenuItem separatorItem]];
    [self addItemTo:window title:NSLocalizedString(@"Bring All to Front", nil)
             action:@selector(arrangeInFront:) key:@"" target:nil];
    [NSApp setWindowsMenu:window];

    return mainMenu;
}

@end
