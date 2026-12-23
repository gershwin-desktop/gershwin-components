/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerMenu_h
#define PlayerMenu_h

#import <AppKit/AppKit.h>

/// Tag of the separator after which the Radio menu lists the stations.
enum { PlayerMenuStationListTag = 9999 };
/// Tag of the separator after which the Podcasts menu lists subscriptions.
enum { PlayerMenuSubscriptionListTag = 9998 };
/// Tags of the main menu items holding the Radio and Podcasts menus: their
/// titles are translated, so the lists are found by tag, not by title.
enum { PlayerMenuRadioMenuTag = 9997, PlayerMenuPodcastsMenuTag = 9996,
       PlayerMenuAudiobooksMenuTag = 9995 };
/// Tag of the separator after which the Audiobooks menu lists the books.
enum { PlayerMenuAudiobookListTag = 9994 };
/// The speeds of Audiobooks > Speed; each item's tag is its speed in
/// hundredths (150 for 1.5x).
extern const int PlayerMenuSpeedTags[];
extern const int PlayerMenuSpeedTagCount;

/**
 * Builds Player's main menu.  Player commands go to the given target;
 * window and text commands go along the responder chain.  Titles, check
 * marks and enabled state are kept up to date by the target's
 * -validateMenuItem:.
 */
@interface PlayerMenu : NSObject
+ (NSMenu *)mainMenuWithTarget:(id)target;
@end

#endif /* PlayerMenu_h */
