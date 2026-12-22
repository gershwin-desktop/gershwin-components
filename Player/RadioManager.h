/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef RadioManager_h
#define RadioManager_h

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "StreamPlayer.h"
#import "PlayerSession.h"

@class RadioStation;
@class RadioManager;

@protocol RadioManagerDelegate <NSObject>
@optional
/// Station list was updated (initial load, search results)
- (void)radioManagerDidUpdateStations:(RadioManager *)manager;
/// Started playing a radio station
- (void)radioManagerDidStartPlaying:(RadioManager *)manager station:(RadioStation *)station;
/// Stopped playback
- (void)radioManagerDidStop:(RadioManager *)manager;
/// An error occurred
- (void)radioManager:(RadioManager *)manager didFailWithError:(NSString *)errorMessage;
/// Status text update (e.g., "Connecting...", "Buffering...")
- (void)radioManagerDidUpdateStatus:(RadioManager *)manager status:(NSString *)status;
/// A station icon was loaded from disk or network; the ItemFlowView should refresh
- (void)radioManager:(RadioManager *)manager didLoadIconAtIndex:(NSUInteger)index;
/// ICY metadata (radio text / StreamTitle) was updated during streaming
- (void)radioManager:(RadioManager *)manager didUpdateRadioText:(NSString *)radioText;
/// Full ICY metadata dictionary (StreamTitle, icy-url, etc.) was updated
- (void)radioManager:(RadioManager *)manager didUpdateMetadata:(NSDictionary *)metadata;
/// The playback state changed (see -state), or a station is being looked up
- (void)radioManagerDidChangeState:(RadioManager *)manager;
@end

/**
 * RadioManager
 *
 * Central coordinator for internet radio functionality.
 * Manages station discovery (via RadioBrowser), stream playback (via StreamPlayer),
 * station icon caching/prefetching, and communicates with the UI layer through
 * RadioManagerDelegate.
 *
 * Singleton - one instance serves the entire application.
 */
@interface RadioManager : NSObject <PlayerSessionDelegate>
{
@private
    PlayerSession *_session;
    PlayerPlaybackState _lastState;  // to tell what a state change was
    BOOL _resolving;                 // a tune URL is being looked up
    NSArray *_stations;               // RadioStation objects
    NSMutableDictionary *_stationImages;  // key: stationId → NSImage
    NSMutableDictionary *_placeholderImages;  // the same stand-in every time
    NSString *_currentStationName;
    NSString *_currentStreamURL;

    // Icon download / cache state
    NSMutableDictionary *_iconIndex;  // key: stationId → {filename, lastAccess, timestamp}
    NSString *_iconCachePath;
    NSMutableSet *_downloadingKeys;
    NSOperationQueue *_iconQueue;
    NSTimeInterval _fadeDuration;
    NSUInteger _tuneAttempt;     // bumped by every new station and by -stop
    NSUInteger _listRequest;     // bumped by every station list asked for
    int _maxCacheEntries;
}

@property (nonatomic, assign) id<RadioManagerDelegate> delegate;
/// The same states as local playback; Paused only for what can pause
/// (podcast episodes), a live station stops instead.
@property (nonatomic, readonly) PlayerPlaybackState state;
@property (nonatomic, readonly) BOOL isPlaying;
/// YES from choosing a station until it plays or fails
@property (nonatomic, readonly) BOOL isConnecting;
/// Pause was pressed while the episode opens: it lands paused.
@property (nonatomic, readonly) BOOL isPausePending;
@property (nonatomic, readonly) BOOL isBuffering;
/// Why the last stream failed or the audio output went away.
@property (nonatomic, readonly) NSError *lastError;
@property (nonatomic, readonly) NSTimeInterval currentTime;
/// 0 for a live stream
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly, copy) NSString *currentStationName;
@property (nonatomic, readonly, copy) NSString *currentStreamURL;
@property (nonatomic, assign) float volume;
@property (nonatomic, assign) BOOL muted;
/// The speed what plays goes at, at the same pitch (1 is normal); kept
/// for the next item, so set it back to 1 for a live station.
@property (nonatomic, assign) float playbackRate;
/// How long stations fade in, out and into each other; 0 switches at once.
@property (nonatomic, assign) NSTimeInterval fadeDuration;
@property (nonatomic, readonly) NSArray *stations;
/// The player of the current station, nil while nothing is tuned in
@property (nonatomic, readonly) StreamPlayer *player;

+ (instancetype)sharedManager;

/// Fetch local stations from the radio directory service
- (void)loadLocalStations;

/// Search stations by query string
- (void)searchStations:(NSString *)query;

/// Begin streaming a station
- (void)playStation:(RadioStation *)station;

/// Stream an arbitrary URL directly
- (void)playURL:(NSString *)urlString;

/// Stream an arbitrary URL directly, showing displayName instead of the
/// URL in status text (e.g. a podcast episode's title).
- (void)playURL:(NSString *)urlString displayName:(NSString *)displayName;
/// The same, starting at the position once open (resuming an episode).
- (void)playURL:(NSString *)urlString displayName:(NSString *)displayName
     startingAt:(NSTimeInterval)position;

/// Pauses or resumes what can pause (an episode); while it opens, the
/// pause is kept until it is open.
- (void)togglePause;
- (void)seekToTime:(NSTimeInterval)seconds;
/// Stop streaming; the sound fades out
- (void)stop;
/// A new player for each station; subclasses may configure it
- (StreamPlayer *)makePlayer;

/// Return the cached icon for a station, or nil if not yet loaded
- (NSImage *)imageForStation:(RadioStation *)station;

/// Start fetching a station's icon from the network
- (void)prefetchIconForStationAtIndex:(NSUInteger)index;

@end

#endif /* RadioManager_h */
