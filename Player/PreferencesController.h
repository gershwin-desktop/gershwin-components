/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PreferencesController_h
#define PreferencesController_h

#import <AppKit/AppKit.h>

/// UserDefaults keys
extern NSString *const PrefKeyYTDLPFormat;
extern NSString *const PrefKeyYTDLPPath;
extern NSString *const PrefKeyFadeEnabled;
extern NSString *const PrefKeyPodcastAutoPlayOldestUnplayed;
extern NSString *const PlayerFadePreferenceDidChangeNotification;

/**
 * PreferencesController
 *
 * A simple preferences panel (nib-less) for configuring yt-dlp behaviour:
 *   - Stream quality / format selector
 *   - yt-dlp binary path
 *
 * Preferences are persisted via NSUserDefaults so they survive app restarts.
 * The window is modeless: every change is saved as it is made, and a
 * change of the fade setting is announced with
 * PlayerFadePreferenceDidChangeNotification.
 */
@interface PreferencesController : NSObject
{
    NSWindow *_panel;
    NSPopUpButton *_formatPopUp;
    NSTextField *_pathField;
    NSTextField *_statusLabel;
    NSButton *_checkButton;
    NSButton *_fadeCheckbox;
    NSPopUpButton *_podcastAutoPlayPopUp;
}

/// Show the preferences window (modal on the given window).
- (void)showPreferencesWindow:(NSWindow *)parentWindow;

/// @return The currently-configured yt-dlp format string from UserDefaults.
+ (NSString *)selectedFormat;

/// @return The path to the yt-dlp binary from UserDefaults.
+ (NSString *)ytdlpPath;

/// How long sound fades in and out and stations cross-fade: 0 when the user
/// switched fading off (on by default).
+ (NSTimeInterval)fadeDuration;

/// Which episode opening a podcast plays (unless one of its episodes is
/// already playing or being resumed): NO (default) the newest episode,
/// YES the oldest one not yet played.
+ (BOOL)podcastAutoPlayOldestUnplayed;

/// Open the preferences panel programmatically (IBAction for menu item).
- (IBAction)openPreferences:(id)sender;

@end

#endif /* PreferencesController_h */
