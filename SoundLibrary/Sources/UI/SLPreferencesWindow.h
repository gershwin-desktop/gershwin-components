/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPreferencesWindow_h
#define SLPreferencesWindow_h

#import <AppKit/AppKit.h>

@class SLPlaybackController;
@class SLLibraryStore;

/// Called after a setting the application acts on changed.
typedef void (^SLPreferencesChanged)(void);

/**
 * Preferences: General (shuffle, the browser), Playback (crossfading,
 * loudness, the equalizer) and Advanced (the music folder).
 */
@interface SLPreferencesWindow : NSObject

- (instancetype)initWithPlayback:(SLPlaybackController *)playback store:(SLLibraryStore *)store;
/// Told when the music folder settings changed.
@property (nonatomic, copy) SLPreferencesChanged folderChanged;
- (void)show;

@end

#endif /* SLPreferencesWindow_h */
