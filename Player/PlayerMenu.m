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

const int PlayerMenuSpeedTags[] = { 50, 75, 100, 125, 150, 175, 200, 250, 300 };
const int PlayerMenuSpeedTagCount = sizeof(PlayerMenuSpeedTags) / sizeof(PlayerMenuSpeedTags[0]);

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
    [self addItemTo:app title:NSLocalizedString(@"About Player", @"")
             action:@selector(orderFrontStandardAboutPanel:) key:@"" target:nil];
    [app addItem:[NSMenuItem separatorItem]];
    [self addItemTo:app title:NSLocalizedString(@"Preferences...", @"")
             action:@selector(openPreferences:) key:@"," target:target];
    [app addItem:[NSMenuItem separatorItem]];
    [self addItemTo:app title:NSLocalizedString(@"Hide Player", @"") action:@selector(hide:) key:@"h" target:nil];
    item = [self addItemTo:app title:NSLocalizedString(@"Hide Others", @"")
                    action:@selector(hideOtherApplications:) key:@"h" target:nil];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [self addItemTo:app title:NSLocalizedString(@"Show All", @"")
             action:@selector(unhideAllApplications:) key:@"" target:nil];
    [app addItem:[NSMenuItem separatorItem]];
    [self addItemTo:app title:NSLocalizedString(@"Quit Player", @"") action:@selector(terminate:) key:@"q" target:nil];

    NSMenu *file = [self addSubmenu:NSLocalizedString(@"File", @"") to:mainMenu];
    item = [self addItemTo:file title:NSLocalizedString(@"New Movie Recording", @"")
                    action:@selector(newMovieRecording:) key:@"n" target:target];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [file addItem:[NSMenuItem separatorItem]];
    [self addItemTo:file title:NSLocalizedString(@"Open...", @"") action:@selector(openFile:) key:@"o" target:target];
    [self addItemTo:file title:NSLocalizedString(@"Open URL...", @"") action:@selector(openURL:) key:@"u" target:target];
    [file addItem:[NSMenuItem separatorItem]];
    [self addItemTo:file title:NSLocalizedString(@"Add Audiobook...", @"")
             action:@selector(addAudiobook:) key:@"O" target:target];

    // For the text fields: radio search and the URL dialog
    NSMenu *edit = [self addSubmenu:NSLocalizedString(@"Edit", @"") to:mainMenu];
    [self addItemTo:edit title:NSLocalizedString(@"Undo", @"") action:@selector(undo:) key:@"z" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Redo", @"") action:@selector(redo:) key:@"Z" target:nil];
    [edit addItem:[NSMenuItem separatorItem]];
    [self addItemTo:edit title:NSLocalizedString(@"Cut", @"") action:@selector(cut:) key:@"x" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Copy", @"") action:@selector(copy:) key:@"c" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Paste", @"") action:@selector(paste:) key:@"v" target:nil];
    [self addItemTo:edit title:NSLocalizedString(@"Select All", @"") action:@selector(selectAll:) key:@"a" target:nil];

    // Space plays and pauses in the window itself: as a menu shortcut
    // without Command it would also fire while typing in a text field.
    NSMenu *playback = [self addSubmenu:NSLocalizedString(@"Playback", @"") to:mainMenu];
    [self addItemTo:playback title:NSLocalizedString(@"Play", @"") action:@selector(playPause:) key:@"" target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Stop", @"") action:@selector(stop:) key:@"." target:target];
    [playback addItem:[NSMenuItem separatorItem]];
    [self addItemTo:playback title:NSLocalizedString(@"Next Track", @"") action:@selector(nextTrack:)
                key:functionKey(NSRightArrowFunctionKey) target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Previous Track", @"") action:@selector(previousTrack:)
                key:functionKey(NSLeftArrowFunctionKey) target:target];
    [playback addItem:[NSMenuItem separatorItem]];
    [self addItemTo:playback title:NSLocalizedString(@"Increase Volume", @"") action:@selector(increaseVolume:)
                key:functionKey(NSUpArrowFunctionKey) target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Decrease Volume", @"") action:@selector(decreaseVolume:)
                key:functionKey(NSDownArrowFunctionKey) target:target];
    item = [self addItemTo:playback title:NSLocalizedString(@"Mute", @"") action:@selector(toggleMute:)
                       key:functionKey(NSDownArrowFunctionKey) target:target];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [playback addItem:[NSMenuItem separatorItem]];
    [self addItemTo:playback title:NSLocalizedString(@"Repeat", @"") action:@selector(toggleRepeat:) key:@"R" target:target];
    [self addItemTo:playback title:NSLocalizedString(@"Shuffle", @"") action:@selector(toggleShuffle:) key:@"S" target:target];

    NSMenu *view = [self addSubmenu:NSLocalizedString(@"View", @"") to:mainMenu];
    [self addItemTo:view title:NSLocalizedString(@"Enter Full Screen", @"")
             action:@selector(toggleFullscreen:) key:@"f" target:target];

    NSMenu *radio = [self addSubmenu:NSLocalizedString(@"Radio", @"") to:mainMenu];
    [[[mainMenu itemArray] lastObject] setTag:PlayerMenuRadioMenuTag];
    [self addItemTo:radio title:NSLocalizedString(@"Internet Radio", @"")
             action:@selector(toggleRadioMode:) key:@"r" target:target];
    item = (NSMenuItem *)[NSMenuItem separatorItem];
    [item setTag:PlayerMenuStationListTag];
    [radio addItem:item];

    NSMenu *podcasts = [self addSubmenu:NSLocalizedString(@"Podcasts", @"") to:mainMenu];
    [[[mainMenu itemArray] lastObject] setTag:PlayerMenuPodcastsMenuTag];
    [self addItemTo:podcasts title:NSLocalizedString(@"Browse Podcasts", @"")
             action:@selector(toggleBrowsePodcasts:) key:@"p" target:target];
    // What SoundLibrary offers too, on the subscriptions both share
    [self addItemTo:podcasts title:NSLocalizedString(@"Subscribe to Podcast...", @"")
             action:@selector(subscribeToPodcastFeed:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Unsubscribe", @"")
             action:@selector(unsubscribeFromPodcast:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Refresh All Podcasts", @"")
             action:@selector(refreshAllPodcasts:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Import Podcasts...", @"")
             action:@selector(importPodcasts:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Export Podcasts...", @"")
             action:@selector(exportPodcasts:) key:@"" target:target];
    [podcasts addItem:[NSMenuItem separatorItem]];
    [self addItemTo:podcasts title:NSLocalizedString(@"Up Next", @"")
             action:@selector(showUpNext:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Play Next", @"")
             action:@selector(playEpisodeNext:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Play Later", @"")
             action:@selector(playEpisodeLater:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Mark as Played", @"")
             action:@selector(markEpisodePlayed:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Mark as Unplayed", @"")
             action:@selector(markEpisodeUnplayed:) key:@"" target:target];
    [podcasts addItem:[NSMenuItem separatorItem]];
    [self addItemTo:podcasts title:NSLocalizedString(@"Skip Back 15 Seconds", @"")
             action:@selector(skipBack:) key:@"" target:target];
    [self addItemTo:podcasts title:NSLocalizedString(@"Skip Forward 30 Seconds", @"")
             action:@selector(skipForward:) key:@"" target:target];
    item = (NSMenuItem *)[NSMenuItem separatorItem];
    [item setTag:PlayerMenuSubscriptionListTag];
    [podcasts addItem:item];

    NSMenu *books = [self addSubmenu:NSLocalizedString(@"Audiobooks", @"") to:mainMenu];
    [[[mainMenu itemArray] lastObject] setTag:PlayerMenuAudiobooksMenuTag];
    [self addItemTo:books title:NSLocalizedString(@"Browse Audiobooks", @"")
             action:@selector(toggleBrowseAudiobooks:) key:@"b" target:target];
    [books addItem:[NSMenuItem separatorItem]];
    item = [self addItemTo:books title:NSLocalizedString(@"Previous Chapter", @"")
                    action:@selector(previousChapter:) key:functionKey(NSLeftArrowFunctionKey) target:target];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    item = [self addItemTo:books title:NSLocalizedString(@"Next Chapter", @"")
                    action:@selector(nextChapter:) key:functionKey(NSRightArrowFunctionKey) target:target];
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [self addItemTo:books title:NSLocalizedString(@"Add Bookmark...", @"")
             action:@selector(addBookmark:) key:@"d" target:target];
    [books addItem:[NSMenuItem separatorItem]];
    [self addItemTo:books title:NSLocalizedString(@"Faster", @"")
             action:@selector(increaseSpeed:) key:@"]" target:target];
    [self addItemTo:books title:NSLocalizedString(@"Slower", @"")
             action:@selector(decreaseSpeed:) key:@"[" target:target];
    NSMenu *speed = [self addSubmenu:NSLocalizedString(@"Speed", @"") to:books];
    int i;
    for (i = 0; i < PlayerMenuSpeedTagCount; i++) {
        int tag = PlayerMenuSpeedTags[i];
        NSString *title = [NSString stringWithFormat:@"%gx", tag / 100.0];
        item = [self addItemTo:speed title:title action:@selector(setPlaybackSpeed:) key:@"" target:target];
        [item setTag:tag];
    }
    [books addItem:[NSMenuItem separatorItem]];
    [self addItemTo:books title:NSLocalizedString(@"Remove Audiobook", @"")
             action:@selector(removeAudiobook:) key:@"" target:target];
    item = (NSMenuItem *)[NSMenuItem separatorItem];
    [item setTag:PlayerMenuAudiobookListTag];
    [books addItem:item];

    NSMenu *window = [self addSubmenu:NSLocalizedString(@"Window", @"") to:mainMenu];
    [self addItemTo:window title:NSLocalizedString(@"Minimize", @"")
             action:@selector(performMiniaturize:) key:@"m" target:nil];
    [self addItemTo:window title:NSLocalizedString(@"Zoom", @"") action:@selector(performZoom:) key:@"" target:nil];
    [self addItemTo:window title:NSLocalizedString(@"Close", @"") action:@selector(performClose:) key:@"w" target:nil];
    [window addItem:[NSMenuItem separatorItem]];
    [self addItemTo:window title:NSLocalizedString(@"Bring All to Front", @"")
             action:@selector(arrangeInFront:) key:@"" target:nil];
    [NSApp setWindowsMenu:window];

    return mainMenu;
}

@end
