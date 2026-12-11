/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLPreferencesWindow_h
#define PLPreferencesWindow_h

#import <AppKit/AppKit.h>

/// The preferences, in the user defaults.
/// Imported photos are copied into the library folder (else referenced).
extern NSString *const PLDefaultsCopyFiles;
/// How imports are split into events (PLEventSplit).
extern NSString *const PLDefaultsEventSplit;
extern NSString *const PLDefaultsShowTitles;
extern NSString *const PLDefaultsShowRatings;
/// Seconds each photo of a slideshow is shown.
extern NSString *const PLDefaultsSlideSeconds;
/// The grid's picture size, and the folder exported to last.
extern NSString *const PLDefaultsThumbnailSize;
extern NSString *const PLDefaultsExportFolder;

/// Posted when a preference that changes the window was set.
extern NSString *const PLPreferencesDidChangeNotification;

/// The values the preferences start with.
void PLRegisterDefaults(void);

/**
 * The Preferences window: importing, events and what the grid shows.
 */
@interface PLPreferencesWindow : NSObject
- (instancetype)initWithLibraryPath:(NSString *)path;
- (void)show;
@end

#endif /* PLPreferencesWindow_h */
