/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideshowSettings.h"

// The seconds are the key Preferences sets
static NSString *const kSecondsKey = @"PictureLibrarySlideSeconds";
static NSString *const kTransitionKey = @"PictureLibrarySlideTransition";
static NSString *const kTransitionSecondsKey = @"PictureLibrarySlideTransitionSeconds";
static NSString *const kPanZoomKey = @"PictureLibrarySlidePanZoom";
static NSString *const kPanZoomAmountKey = @"PictureLibrarySlidePanZoomAmount";
static NSString *const kShuffleKey = @"PictureLibrarySlideShuffle";
static NSString *const kRepeatKey = @"PictureLibrarySlideRepeat";
static NSString *const kSoundtrackKey = @"PictureLibrarySlideSoundtrack";
static NSString *const kPlaylistKey = @"PictureLibrarySlidePlaylist";
static NSString *const kSongsKey = @"PictureLibrarySlideSongs";
static NSString *const kFitKey = @"PictureLibrarySlideFitToMusic";

static const double kDefaultSeconds = 3;
static const double kDefaultTransitionSeconds = 1.5;

@implementation PLSlideshowSettings

- (instancetype)init
{
    self = [super init];
    if (self) {
        _secondsPerPhoto = kDefaultSeconds;
        _transition = PLSlideTransitionDissolve;
        _transitionSeconds = kDefaultTransitionSeconds;
        _panAndZoom = YES;
        _panZoomAmount = PLPanZoomMedium;
        _repeat = YES;
        _songIDs = @[];
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    PLSlideshowSettings *c = [[PLSlideshowSettings alloc] init];
    c.secondsPerPhoto = _secondsPerPhoto;
    c.transition = _transition;
    c.transitionSeconds = _transitionSeconds;
    c.panAndZoom = _panAndZoom;
    c.panZoomAmount = _panZoomAmount;
    c.shuffle = _shuffle;
    c.repeat = _repeat;
    c.soundtrack = _soundtrack;
    c.playlistID = _playlistID;
    c.songIDs = _songIDs;
    c.fitToMusic = _fitToMusic;
    return c;
}

static id valueOfClass(NSUserDefaults *d, NSString *key, Class cls)
{
    id value = [d objectForKey:key];
    return [value isKindOfClass:cls] ? value : nil;
}

+ (instancetype)settingsFromDefaults:(NSUserDefaults *)d
{
    PLSlideshowSettings *s = [[PLSlideshowSettings alloc] init];
    NSNumber *n = valueOfClass(d, kSecondsKey, [NSNumber class]);
    if (n && [n doubleValue] >= 1 && [n doubleValue] <= 60) {
        s.secondsPerPhoto = [n doubleValue];
    }
    n = valueOfClass(d, kTransitionKey, [NSNumber class]);
    if (n && ([n integerValue] == PLSlideTransitionDissolve || [n integerValue] == PLSlideTransitionFadeThroughBlack)) {
        s.transition = (PLSlideTransition)[n integerValue];
    }
    n = valueOfClass(d, kTransitionSecondsKey, [NSNumber class]);
    if (n && [n doubleValue] >= 0.25 && [n doubleValue] <= 5) {
        s.transitionSeconds = [n doubleValue];
    }
    n = valueOfClass(d, kPanZoomKey, [NSNumber class]);
    if (n) {
        s.panAndZoom = [n boolValue];
    }
    n = valueOfClass(d, kPanZoomAmountKey, [NSNumber class]);
    if (n && [n integerValue] >= PLPanZoomSubtle && [n integerValue] <= PLPanZoomStrong) {
        s.panZoomAmount = (PLPanZoomAmount)[n integerValue];
    }
    s.shuffle = [valueOfClass(d, kShuffleKey, [NSNumber class]) boolValue];
    n = valueOfClass(d, kRepeatKey, [NSNumber class]);
    if (n) {
        s.repeat = [n boolValue];
    }
    n = valueOfClass(d, kSoundtrackKey, [NSNumber class]);
    if (n && [n integerValue] >= PLSoundtrackKindNone && [n integerValue] <= PLSoundtrackKindSongs) {
        s.soundtrack = (PLSoundtrackKind)[n integerValue];
    }
    s.playlistID = valueOfClass(d, kPlaylistKey, [NSString class]);
    NSMutableArray *songs = [NSMutableArray array];
    for (id songID in valueOfClass(d, kSongsKey, [NSArray class])) {
        if ([songID isKindOfClass:[NSNumber class]]) {
            [songs addObject:songID];
        }
    }
    s.songIDs = songs;
    s.fitToMusic = [valueOfClass(d, kFitKey, [NSNumber class]) boolValue];
    return s;
}

- (void)saveToDefaults:(NSUserDefaults *)d
{
    [d setDouble:_secondsPerPhoto forKey:kSecondsKey];
    [d setInteger:_transition forKey:kTransitionKey];
    [d setDouble:_transitionSeconds forKey:kTransitionSecondsKey];
    [d setBool:_panAndZoom forKey:kPanZoomKey];
    [d setInteger:_panZoomAmount forKey:kPanZoomAmountKey];
    [d setBool:_shuffle forKey:kShuffleKey];
    [d setBool:_repeat forKey:kRepeatKey];
    [d setInteger:_soundtrack forKey:kSoundtrackKey];
    if (_playlistID) {
        [d setObject:_playlistID forKey:kPlaylistKey];
    } else {
        [d removeObjectForKey:kPlaylistKey];
    }
    [d setObject:_songIDs ?: @[] forKey:kSongsKey];
    [d setBool:_fitToMusic forKey:kFitKey];
}

@end
