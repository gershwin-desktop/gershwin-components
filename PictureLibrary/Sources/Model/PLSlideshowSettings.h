/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSlideshowSettings_h
#define PLSlideshowSettings_h

#import <Foundation/Foundation.h>
#import "PLPanZoom.h"

/// Where a slideshow's music comes from.
typedef NS_ENUM(NSInteger, PLSoundtrackKind) {
    PLSoundtrackKindNone = 0,
    PLSoundtrackKindPlaylist = 1,
    PLSoundtrackKindSongs = 2
};

/**
 * How a slideshow plays, kept in the user defaults so the next show
 * plays the same way.  The seconds per photo are the Preferences' own.
 */
@interface PLSlideshowSettings : NSObject <NSCopying>
@property (nonatomic, assign) double secondsPerPhoto;
@property (nonatomic, assign) PLSlideTransition transition;
@property (nonatomic, assign) double transitionSeconds;
@property (nonatomic, assign) BOOL panAndZoom;
@property (nonatomic, assign) PLPanZoomAmount panZoomAmount;
@property (nonatomic, assign) BOOL shuffle;
@property (nonatomic, assign) BOOL repeat;
@property (nonatomic, assign) PLSoundtrackKind soundtrack;
/// The playlist's persistent ID in SoundLibrary.
@property (nonatomic, copy) NSString *playlistID;
/// The chosen songs' track IDs (NSNumber), in order.
@property (nonatomic, copy) NSArray *songIDs;
/// The photos are spread over the music's length.
@property (nonatomic, assign) BOOL fitToMusic;

/// As last used; anything unreadable has its usual value.
+ (instancetype)settingsFromDefaults:(NSUserDefaults *)defaults;
- (void)saveToDefaults:(NSUserDefaults *)defaults;
@end

#endif /* PLSlideshowSettings_h */
