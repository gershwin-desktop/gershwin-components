/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerToolbar_h
#define PlayerToolbar_h

#import <AppKit/AppKit.h>
#import "PlayerViewState.h"

/// The toolbar of each screen that has one, so the theme draws the row of
/// controls above the content like every window's toolbar. Each screen has
/// its own toolbar (and identifier), since each shows other controls; the
/// local player has none. The controller makes the controls and keeps
/// driving them (search, subscribe, back); this only puts them into the
/// toolbars.
extern NSString *const PlayerRadioToolbarIdentifier;
extern NSString *const PlayerPodcastShowsToolbarIdentifier;
extern NSString *const PlayerPodcastEpisodesToolbarIdentifier;

extern NSString *const PlayerToolbarRadioSearchItemIdentifier;
extern NSString *const PlayerToolbarPodcastSearchItemIdentifier;
extern NSString *const PlayerToolbarSubscribeItemIdentifier;
extern NSString *const PlayerToolbarBackItemIdentifier;

@interface PlayerToolbars : NSObject <NSToolbarDelegate>
{
    NSTextField *_radioSearchField;
    NSTextField *_podcastSearchField;
    NSButton *_subscribeButton;
    NSButton *_backButton;
    NSToolbar *_radioToolbar;
    NSToolbar *_showsToolbar;
    NSToolbar *_episodesToolbar;
}

- (instancetype)initWithRadioSearchField:(NSTextField *)radioSearchField
                      podcastSearchField:(NSTextField *)podcastSearchField
                         subscribeButton:(NSButton *)subscribeButton
                              backButton:(NSButton *)backButton;

/// The toolbar of a screen; nil for the local player, which has none.
- (NSToolbar *)toolbarForScreen:(PlayerViewScreen)screen;

/// The items a toolbar starts with, by its identifier; nil for an unknown one.
+ (NSArray *)defaultItemIdentifiersForToolbar:(NSString *)toolbarIdentifier;

/// The toolbars must not call back into this object once it is gone.
- (void)invalidate;

@end

#endif /* PlayerToolbar_h */
