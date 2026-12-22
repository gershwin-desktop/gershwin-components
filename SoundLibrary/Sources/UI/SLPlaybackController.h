/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPlaybackController_h
#define SLPlaybackController_h

#import <Foundation/Foundation.h>
#import "PlayerPlaybackMachine.h"
#import "SLViewState.h"
#import "SLPlayRules.h"

@class SLTrack;
@class SLPlaybackController;
@class RadioStation;
@class SLEqualizerPreset;

@protocol SLPlaybackControllerDelegate <NSObject>
/// The state, the song or the stream changed.
- (void)playbackDidChange:(SLPlaybackController *)playback;
/// A song stopped sounding: it counts as the outcome says.  A song that
/// remembers its position is given where it was left (milliseconds).
- (void)playback:(SLPlaybackController *)playback trackDidStop:(SLTrack *)track
         outcome:(SLPlayOutcome)outcome bookmark:(NSInteger)bookmark;
@optional
/// A podcast episode played to its end by itself (not stopped).
- (void)playbackEpisodeDidEnd:(SLPlaybackController *)playback;
@optional
/// Radio: the station list changed.
- (void)playbackStationsDidChange:(SLPlaybackController *)playback;
@optional
/// The icon of the station at INDEX of the station list arrived.
- (void)playback:(SLPlaybackController *)playback didLoadIconOfStationAtIndex:(NSUInteger)index;
@end

/**
 * What plays: songs of the library through Player's playback engine
 * (PlayerSession on a StreamPlayer), or a radio station or podcast
 * episode through Player's RadioManager.  Only one of them sounds at a
 * time; the window asks this one object what to show.
 */
@interface SLPlaybackController : NSObject

@property (nonatomic, weak) id<SLPlaybackControllerDelegate> delegate;
@property (nonatomic, assign) BOOL shuffle;
/// What shuffle keeps together; takes effect at once while a list plays.
@property (nonatomic, assign) SLShuffleMode shuffleMode;
/// Seconds a song that ends overlaps the next one as it fades out; 0
/// for none (songs then follow each other end to end).
@property (nonatomic, assign) NSTimeInterval crossfade;
/// Pausing, stopping, resuming, switching and streams fade in and out
/// (SLFadeLength), as in Player; otherwise they happen at once.
@property (nonatomic, assign) BOOL fadesEnabled;
@property (nonatomic, assign) SLRepeatMode repeatMode;
/// 0 to 1.
@property (nonatomic, assign) float volume;

/// Songs are played at the same loudness, as far as it was measured.
@property (nonatomic, assign) BOOL levelsLoudness;
/// The equalizer shapes every song without a preset of its own.
@property (nonatomic, assign) BOOL equalizerEnabled;
/// What the equalizer is set to; its name is that of a preset, or
/// "Manual" once the sliders moved away from one.
@property (nonatomic, copy) SLEqualizerPreset *equalizerPreset;
/// The presets the user made, in the order made.
@property (nonatomic, readonly) NSArray *userPresets;
/// Built-in presets, then the user's.
- (NSArray *)allPresets;
/// Keeps the equalizer's setting as a preset of that name, replacing one
/// of the user's of the name.
- (void)saveEqualizerPresetNamed:(NSString *)name;
- (void)deleteUserPresetNamed:(NSString *)name;
/// A song's settings that shape its sound changed (its preset, its
/// volume adjustment): what plays takes them up.
- (void)soundSettingsDidChange;

/// The song that plays (or is chosen to), nil while a stream plays.
@property (nonatomic, readonly) SLTrack *currentTrack;
/// The songs handed to the player, in playing order before shuffling.
@property (nonatomic, readonly) NSArray *playingTracks;
/// What the songs are being played from (the source list item).
@property (nonatomic, readonly) id playingSource;
/// A radio station or an episode is what plays.
@property (nonatomic, readonly) BOOL streaming;
@property (nonatomic, readonly) NSString *streamTitle;
@property (nonatomic, readonly) NSString *streamSubtitle;
@property (nonatomic, readonly) BOOL live;

- (instancetype)init;

/// Plays the songs from the one given, in the order given.
- (void)playTracks:(NSArray *)tracks startingAt:(SLTrack *)track source:(id)source;
- (void)playStation:(RadioStation *)station;
- (void)playEpisodeURL:(NSString *)url title:(NSString *)title show:(NSString *)show;
/// Plays an episode from POSITION at RATE (1 is normal speed).
- (void)playEpisodeURL:(NSString *)url title:(NSString *)title show:(NSString *)show
            startingAt:(NSTimeInterval)position rate:(float)rate;
/// Whether a podcast episode plays (or is paused): Next and Previous
/// then skip within it.
- (BOOL)playingEpisode;
/// The speed the episode plays at.
@property (nonatomic, assign) float episodeRate;

- (void)togglePlayPause;
- (void)stop;
- (void)next;
- (void)previous;
- (void)seekTo:(NSTimeInterval)seconds;
/// Moves within the episode that plays by DELTA seconds.
- (void)skipBy:(NSTimeInterval)delta;
/// Something is chosen that Play would start or resume.
- (BOOL)hasSomethingToPlay;

- (PlayerPlaybackState)state;
/// Notes how far the song that plays got, as stopping would, so that it
/// is in the library before it is saved on quitting.
- (void)noteListeningBeforeQuitting;
/// Turns what is heard down to a share of the volume without changing
/// the volume setting: the fade out on quitting.
- (void)setOutputLevel:(float)level;
- (BOOL)pausePending;
- (BOOL)buffering;
- (NSString *)errorText;
- (NSTimeInterval)position;
- (NSTimeInterval)duration;
- (BOOL)hasNext;
- (BOOL)hasPrevious;

/// Queues the songs to come up: right after the song that plays (next),
/// or after the songs queued before.  With nothing playing they play.
- (void)queueTracks:(NSArray *)tracks next:(BOOL)next;
/// The songs still to come, in playing order.
- (NSArray *)upcomingTracks;
/// Jumps to a song still to come.
- (void)playUpcomingTrack:(SLTrack *)track;

/// The songs removed from the library: what plays of them stops.
- (void)tracksWereRemoved:(NSArray *)tracks;

@end

#endif /* SLPlaybackController_h */
