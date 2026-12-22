/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlaybackController.h"
#import "SLSongList.h"
#import "SLTrack.h"
#import "PlayerSession.h"
#import "PlayerPlaylist.h"
#import "StreamPlayer.h"
#import "PodcastListening.h"
#import "RadioManager.h"
#import "RadioStation.h"
#import "SLEqualizer.h"

static NSString *const kEqualizerOnKey = @"SoundLibraryEqualizerOn";
static NSString *const kEqualizerKey = @"SoundLibraryEqualizer";
static NSString *const kUserPresetsKey = @"SoundLibraryEqualizerPresets";
static NSString *const kLevelingKey = @"SoundLibraryLevelLoudness";

typedef void (^SLShaperSetup)(NSString *item, SLSoundShaper *shaper);

/// A player whose sound is shaped for each song before it starts, so its
/// first samples are already right.
@interface SLShapedPlayer : StreamPlayer
@property (nonatomic, readonly) SLSoundShaper *shaper;
@property (nonatomic, copy) SLShaperSetup setup;
@end

@implementation SLShapedPlayer

- (instancetype)init
{
    self = [super init];
    if (self) {
        _shaper = [[SLSoundShaper alloc] init];
        [self setAudioProcessor:_shaper];
    }
    return self;
}

- (void)playURL:(NSString *)url
{
    if (_setup) {
        _setup(url, _shaper);
    }
    [super playURL:url];
}

@end

static NSString *const kFadeEnabledKey = @"SoundLibraryFadeEnabled";

@interface SLPlaybackController () <PlayerSessionDelegate, RadioManagerDelegate>
@end

@implementation SLPlaybackController
{
    PlayerSession *_session;
    SLPlaybackItems *_items;
    NSTimer *_positionWatch;
    // The song that was current, and how far it got, to tell a play that
    // ended from one that was skipped
    SLTrack *_watchedTrack;
    NSTimeInterval _watchedFrom;
    NSTimeInterval _watchedPosition;
    NSTimeInterval _watchedDuration;
    BOOL _countedWatched;
    NSString *_episodeTitle;
    NSString *_episodeShow;
    NSMutableArray *_userPresets;
    // The item index of the last song queued to come up
    NSUInteger _queueAnchor;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        [self loadEqualizer];
        _queueAnchor = NSNotFound;
        __weak SLPlaybackController *weakSelf = self;
        SLShaperSetup setup = ^(NSString *item, SLSoundShaper *shaper) {
            [weakSelf shape:shaper forItem:item];
        };
        SLShapedPlayer *player = [[SLShapedPlayer alloc] init];
        [player setSetup:setup];
        _session = [[PlayerSession alloc] initWithMedia:player];
        [_session setDelegate:self];
        [_session setMediaFactory:^id<MediaPlayback>(void) {
            SLShapedPlayer *p = [[SLShapedPlayer alloc] init];
            [p setSetup:setup];
            return p;
        }];
        [[RadioManager sharedManager] setDelegate:self];

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        // Fading is on unless it was switched off, as in Player
        _fadesEnabled = [defaults objectForKey:kFadeEnabledKey] == nil || [defaults boolForKey:kFadeEnabledKey];
        id volume = [defaults objectForKey:@"SoundLibraryVolume"];
        self.volume = volume ? [volume floatValue] : 0.8f;
        _shuffleMode = (SLShuffleMode)[defaults integerForKey:@"SoundLibraryShuffleBy"];
        self.crossfade = [defaults doubleForKey:@"SoundLibraryCrossfade"];
        self.shuffle = [defaults boolForKey:@"SoundLibraryShuffle"];
        self.repeatMode = (SLRepeatMode)[defaults integerForKey:@"SoundLibraryRepeat"];
        _positionWatch = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
                                                        selector:@selector(watchPosition:)
                                                        userInfo:nil repeats:YES];
    }
    return self;
}

- (void)dealloc
{
    [_positionWatch invalidate];
    [_session setDelegate:nil];
}

#pragma mark - Settings

- (void)setShuffle:(BOOL)shuffle
{
    _shuffle = shuffle;
    [self applyShuffle];
    [[NSUserDefaults standardUserDefaults] setBool:shuffle forKey:@"SoundLibraryShuffle"];
}

- (void)setShuffleMode:(SLShuffleMode)mode
{
    if (mode != SLShuffleSongs && mode != SLShuffleAlbums && mode != SLShuffleGroupings) {
        mode = SLShuffleSongs;
    }
    _shuffleMode = mode;
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:@"SoundLibraryShuffleBy"];
    if (_shuffle) {
        [self applyShuffle];
    }
}

// Player's list shuffles songs on its own; albums and groupings are laid
// out here, in the list's playing order, the song that plays first
- (void)applyShuffle
{
    PlayerPlaylist *playlist = [_session playlist];
    // Setting it again lays out a new order
    [playlist setShuffle:NO];
    if (!_shuffle) {
        return;
    }
    [playlist setShuffle:YES];
    NSArray *tracks = [_items tracks];
    if (_shuffleMode == SLShuffleSongs || [tracks count] < 2 || [playlist count] != [tracks count]) {
        return;
    }
    NSUInteger current = [playlist currentIndex];
    NSArray *order = SLShuffledOrder(tracks, current == NSNotFound ? 0 : current, _shuffleMode);
    NSArray *items = [_items items];
    for (NSUInteger k = 1; k < [order count]; k++) {
        [playlist placeItem:items[[order[k] unsignedIntegerValue]]
                 afterIndex:[order[k - 1] unsignedIntegerValue]];
    }
}

- (void)setCrossfade:(NSTimeInterval)seconds
{
    _crossfade = SLFadeLengthsFor(YES, seconds).crossfade;
    [self applyFades];
    [[NSUserDefaults standardUserDefaults] setDouble:_crossfade forKey:@"SoundLibraryCrossfade"];
}

- (void)setFadesEnabled:(BOOL)fades
{
    _fadesEnabled = fades;
    [self applyFades];
    [[NSUserDefaults standardUserDefaults] setBool:fades forKey:kFadeEnabledKey];
}

// Applied at once, also to what plays now
- (void)applyFades
{
    SLFadeLengths lengths = SLFadeLengthsFor(_fadesEnabled, _crossfade);
    [_session setFadeDuration:lengths.fade];
    [_session setCrossfadeDuration:lengths.crossfade];
    [[RadioManager sharedManager] setFadeDuration:lengths.streams];
}

- (void)setRepeatMode:(SLRepeatMode)mode
{
    if (mode != SLRepeatOff && mode != SLRepeatAll && mode != SLRepeatOne) {
        mode = SLRepeatOff;
    }
    _repeatMode = mode;
    [[_session playlist] setRepeat:mode == SLRepeatAll];
    [[_session playlist] setRepeatOne:mode == SLRepeatOne];
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:@"SoundLibraryRepeat"];
}

- (void)setOutputLevel:(float)level
{
    float heard = _volume * MAX(0.0f, MIN(1.0f, level));
    [_session setVolume:heard];
    [[RadioManager sharedManager] setVolume:heard];
}

- (void)setVolume:(float)volume
{
    _volume = MAX(0.0f, MIN(1.0f, volume));
    [_session setVolume:_volume];
    [[RadioManager sharedManager] setVolume:_volume];
    [[NSUserDefaults standardUserDefaults] setFloat:_volume forKey:@"SoundLibraryVolume"];
}

#pragma mark - Equalizer

- (void)loadEqualizer
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    _userPresets = [NSMutableArray array];
    for (id plist in [defaults arrayForKey:kUserPresetsKey]) {
        SLEqualizerPreset *p = [SLEqualizerPreset presetWithPropertyList:plist];
        if (p) {
            [_userPresets addObject:p];
        }
    }
    _equalizerEnabled = [defaults boolForKey:kEqualizerOnKey];
    _levelsLoudness = [defaults boolForKey:kLevelingKey];
    _equalizerPreset = [SLEqualizerPreset presetWithPropertyList:[defaults objectForKey:kEqualizerKey]];
    if (_equalizerPreset == nil) {
        _equalizerPreset = [[SLEqualizerPreset builtInPresets][0] copy];
    }
}

- (void)setLevelsLoudness:(BOOL)levels
{
    _levelsLoudness = levels;
    [[NSUserDefaults standardUserDefaults] setBool:levels forKey:kLevelingKey];
    [self soundSettingsDidChange];
}

- (NSArray *)userPresets
{
    return [_userPresets copy];
}

- (NSArray *)allPresets
{
    return [[SLEqualizerPreset builtInPresets] arrayByAddingObjectsFromArray:_userPresets];
}

- (void)setEqualizerEnabled:(BOOL)enabled
{
    _equalizerEnabled = enabled;
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kEqualizerOnKey];
    [self soundSettingsDidChange];
}

- (void)setEqualizerPreset:(SLEqualizerPreset *)preset
{
    _equalizerPreset = [preset copy];
    [[NSUserDefaults standardUserDefaults] setObject:[_equalizerPreset propertyList] forKey:kEqualizerKey];
    [self soundSettingsDidChange];
}

- (void)storeUserPresets
{
    NSMutableArray *list = [NSMutableArray array];
    for (SLEqualizerPreset *p in _userPresets) {
        [list addObject:[p propertyList]];
    }
    [[NSUserDefaults standardUserDefaults] setObject:list forKey:kUserPresetsKey];
}

- (void)saveEqualizerPresetNamed:(NSString *)name
{
    SLEqualizerPreset *p = [_equalizerPreset copy];
    p.name = name;
    NSUInteger i;
    for (i = 0; i < [_userPresets count]; i++) {
        if ([[_userPresets[i] name] isEqual:name]) {
            break;
        }
    }
    if (i < [_userPresets count]) {
        _userPresets[i] = p;
    } else {
        [_userPresets addObject:p];
    }
    [self storeUserPresets];
    [self setEqualizerPreset:p];
}

- (void)deleteUserPresetNamed:(NSString *)name
{
    NSIndexSet *gone = [_userPresets indexesOfObjectsPassingTest:^BOOL(id p, NSUInteger i, BOOL *stop) {
        return [[p name] isEqual:name];
    }];
    [_userPresets removeObjectsAtIndexes:gone];
    [self storeUserPresets];
}

// A song's own preset wins over the equalizer, so a song set to "Spoken
// Word" sounds so whatever plays around it
- (void)shape:(SLSoundShaper *)shaper forItem:(NSString *)item
{
    SLTrack *track = nil;
    NSUInteger index = [[_items items] indexOfObject:item];
    if (index != NSNotFound) {
        track = [_items tracks][index];
    }
    SLEqualizerPreset *preset = nil;
    if ([track.equalizer length] > 0) {
        preset = [SLEqualizerPreset presetNamed:track.equalizer userPresets:_userPresets];
    }
    if (preset == nil && _equalizerEnabled) {
        preset = _equalizerPreset;
    }
    [shaper setPreset:preset];
    [shaper setGain:SLGainOfTrack(track, _levelsLoudness)];
}

- (void)soundSettingsDidChange
{
    id media = [_session media];
    if ([media isKindOfClass:[SLShapedPlayer class]] && [media currentURL]) {
        [self shape:[media shaper] forItem:[media currentURL]];
    }
}

#pragma mark - Commands

- (void)playTracks:(NSArray *)tracks startingAt:(SLTrack *)track source:(id)source
{
    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks:tracks chosen:track];
    if ([[items items] count] == 0) {
        return;
    }
    NSUInteger index = track ? [items indexOfTrack:track] : 0;
    if (index == NSNotFound) {
        index = 0;
    }
    [self stopStream];
    [self noteWatchedTrackEnded:YES];
    _items = items;
    _playingSource = source;
    _queueAnchor = NSNotFound;
    // The settings belong to the list, which the session replaces
    [_session playItems:[items items] fromIndex:index];
    [[_session playlist] setRepeat:_repeatMode == SLRepeatAll];
    [[_session playlist] setRepeatOne:_repeatMode == SLRepeatOne];
    if (_shuffle) {
        [self applyShuffle];
    }
    [self beginWatching];
    [self changed];
}

- (void)queueTracks:(NSArray *)tracks next:(BOOL)next
{
    if ([tracks count] == 0) {
        return;
    }
    if (_streaming || _items == nil || [_session state] == PlayerPlaybackEmpty
        || [_session state] == PlayerPlaybackStopped) {
        [self playTracks:tracks startingAt:tracks[0] source:nil];
        return;
    }
    _queueAnchor = SLQueueTracks([_session playlist], _items, tracks, next, _queueAnchor);
    [self changed];
}

- (NSArray *)upcomingTracks
{
    if (_streaming || _items == nil) {
        return @[];
    }
    return SLUpcomingTracks([_session playlist], _items);
}

- (void)playUpcomingTrack:(SLTrack *)track
{
    NSUInteger index = [_items indexOfTrack:track];
    if (index == NSNotFound || _streaming) {
        return;
    }
    [self noteWatchedTrackEnded:YES];
    [_session playItemAtIndex:index];
}

- (void)stopMusic
{
    if ([_session state] != PlayerPlaybackEmpty && [_session state] != PlayerPlaybackStopped) {
        [self noteWatchedTrackEnded:NO];
        [_session stop];
    }
}

- (void)stopStream
{
    if (_streaming) {
        _streaming = NO;
        [[RadioManager sharedManager] stop];
    }
}

- (void)playStation:(RadioStation *)station
{
    [self stopMusic];
    _streaming = YES;
    _live = YES;
    _episodeTitle = nil;
    _episodeShow = nil;
    // A live station cannot go faster than it is sent
    [[RadioManager sharedManager] setPlaybackRate:1];
    [[RadioManager sharedManager] playStation:station];
    [self changed];
}

- (void)playEpisodeURL:(NSString *)url title:(NSString *)title show:(NSString *)show
{
    [self playEpisodeURL:url title:title show:show startingAt:0 rate:1];
}

- (void)playEpisodeURL:(NSString *)url title:(NSString *)title show:(NSString *)show
            startingAt:(NSTimeInterval)position rate:(float)rate
{
    [self stopMusic];
    _streaming = YES;
    _live = NO;
    _episodeTitle = [title copy];
    _episodeShow = [show copy];
    RadioManager *radio = [RadioManager sharedManager];
    [radio setPlaybackRate:rate];
    [radio playURL:url displayName:title startingAt:position];
    [self changed];
}

- (BOOL)playingEpisode
{
    return _streaming && !_live && [[RadioManager sharedManager] currentStreamURL] != nil;
}

- (float)episodeRate
{
    return [[RadioManager sharedManager] playbackRate];
}

- (void)setEpisodeRate:(float)rate
{
    [[RadioManager sharedManager] setPlaybackRate:rate];
    [self changed];
}

- (void)skipBy:(NSTimeInterval)delta
{
    if ([self playingEpisode]) {
        [self seekTo:PodcastSkipTarget([self position], delta, [self duration])];
    }
}

- (void)togglePlayPause
{
    if (_streaming) {
        RadioManager *radio = [RadioManager sharedManager];
        if (_live && [radio state] != PlayerPlaybackStopped) {
            // A live station cannot pause: it stops, and plays again from now
            [radio stop];
        } else if (_live && [radio currentStreamURL]) {
            [radio playURL:[radio currentStreamURL] displayName:[radio currentStationName]];
        } else {
            [radio togglePause];
        }
        [self changed];
        return;
    }
    [_session togglePlayPause];
}

- (void)stop
{
    [self stopStream];
    [self stopMusic];
    [self changed];
}

- (void)next
{
    if ([self playingEpisode]) {
        [self skipBy:PodcastSkipForwardSeconds];
        return;
    }
    if (!_streaming) {
        [self noteWatchedTrackEnded:YES];
        [_session next];
    }
}

- (void)previous
{
    if ([self playingEpisode]) {
        [self skipBy:-PodcastSkipBackSeconds];
        return;
    }
    if (!_streaming) {
        [self noteWatchedTrackEnded:YES];
        [_session previous];
    }
}

- (void)seekTo:(NSTimeInterval)seconds
{
    if (_streaming) {
        [[RadioManager sharedManager] seekToTime:seconds];
    } else {
        [_session seekToTime:seconds];
    }
}

- (BOOL)hasSomethingToPlay
{
    if (_streaming) {
        return YES;
    }
    return [[_session playlist] count] > 0;
}

- (void)tracksWereRemoved:(NSArray *)tracks
{
    if (_items == nil) {
        return;
    }
    for (SLTrack *t in tracks) {
        if ([_items indexOfTrack:t] != NSNotFound) {
            // The player's list holds files that are no longer songs
            [_session stop];
            _items = nil;
            _watchedTrack = nil;
            [self changed];
            return;
        }
    }
}

#pragma mark - State

- (SLTrack *)currentTrack
{
    if (_streaming || _items == nil) {
        return nil;
    }
    NSUInteger index = [[_session playlist] currentIndex];
    return index < [[_items tracks] count] ? [_items tracks][index] : nil;
}

- (NSArray *)playingTracks
{
    return [_items tracks];
}

- (PlayerPlaybackState)state
{
    return _streaming ? [[RadioManager sharedManager] state] : [_session state];
}

- (BOOL)pausePending
{
    return _streaming ? [[RadioManager sharedManager] isPausePending] : [_session isPausePending];
}

- (BOOL)buffering
{
    return _streaming ? [[RadioManager sharedManager] isBuffering] : [_session isBuffering];
}

- (NSString *)errorText
{
    NSError *error = _streaming ? [[RadioManager sharedManager] lastError] : [_session lastError];
    return [error localizedDescription];
}

- (NSTimeInterval)position
{
    return _streaming ? [[RadioManager sharedManager] currentTime] : [_session currentTime];
}

- (NSTimeInterval)duration
{
    if (_streaming) {
        return [[RadioManager sharedManager] duration];
    }
    NSTimeInterval d = [_session duration];
    // Before the file is open the library knows its length
    if (d <= 0) {
        d = [[self currentTrack] totalTime] / 1000.0;
    }
    return d;
}

- (BOOL)hasNext
{
    return [self playingEpisode] || (!_streaming && [_session canGoNext]);
}

- (BOOL)hasPrevious
{
    return [self playingEpisode] || (!_streaming && [_session canGoPrevious]);
}

- (NSString *)streamTitle
{
    if (!_streaming) {
        return nil;
    }
    return _episodeTitle ?: [[RadioManager sharedManager] currentStationName];
}

- (NSString *)streamSubtitle
{
    return _streaming ? _episodeShow : nil;
}

- (void)changed
{
    [_delegate playbackDidChange:self];
}

#pragma mark - Counting plays

// The song that is now current starts being watched, from its start time
// or where it was left
- (void)beginWatching
{
    SLTrack *current = [self currentTrack];
    _watchedTrack = current;
    _countedWatched = NO;
    _watchedFrom = current ? SLStartPositionOfTrack(current) : 0;
    _watchedPosition = _watchedFrom;
    _watchedDuration = 0;
    if (_watchedFrom > 0) {
        [_session seekToTime:_watchedFrom];
    }
}

- (void)watchPosition:(NSTimer *)timer
{
    SLTrack *current = [self currentTrack];
    PlayerPlaybackState state = [_session state];
    if (current != _watchedTrack) {
        [self noteWatchedTrackEnded:NO];
        [self beginWatching];
    }
    if (current && (state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused)) {
        _watchedPosition = [_session currentTime];
        _watchedDuration = [_session duration];
        // A stop time ends the song early, as if it ended there
        NSTimeInterval end = SLEndPositionOfTrack(current, _watchedDuration);
        if (current.stopTime > 0 && end > 0 && _watchedPosition >= end && state == PlayerPlaybackPlaying) {
            [self noteWatchedTrackEnded:NO];
            if ([_session canGoNext]) {
                [_session next];
            } else {
                [_session stop];
            }
        }
    }
    if (state == PlayerPlaybackPlaying || _streaming) {
        // The position moves on its own; the window shows it
        [self changed];
    }
}

// byUser: the listener moved on (Next, another song), so leaving early
// counts as a skip
- (void)noteListeningBeforeQuitting
{
    if (_watchedTrack != nil && _watchedTrack == [self currentTrack] && [_session state] == PlayerPlaybackPlaying) {
        _watchedPosition = [_session currentTime];
    }
    // Quitting is not passing a song over: it never counts as a skip
    [self noteWatchedTrackEnded:NO];
}

- (void)noteWatchedTrackEnded:(BOOL)byUser
{
    if (_watchedTrack == nil || _countedWatched) {
        return;
    }
    // Only a song the listener leaves is still the player's; one that
    // ended (or repeats) has its last position recorded already
    if (byUser && _watchedTrack == [self currentTrack] && [_session state] == PlayerPlaybackPlaying) {
        _watchedPosition = [_session currentTime];
    }
    _countedWatched = YES;
    SLPlayOutcome outcome = SLOutcomeOfPlay(_watchedTrack, _watchedFrom, _watchedPosition, _watchedDuration);
    if (outcome == SLPlayOutcomeSkipped && !byUser) {
        outcome = SLPlayOutcomeNone;
    }
    NSInteger bookmark = SLBookmarkAfterPlay(_watchedTrack, _watchedPosition, outcome);
    [_delegate playback:self trackDidStop:_watchedTrack outcome:outcome bookmark:bookmark];
}

#pragma mark - PlayerSessionDelegate

- (void)playerSessionDidChangeState:(PlayerSession *)session
{
    [self changed];
}

- (void)playerSessionDidChangeTrack:(PlayerSession *)session
{
    // The song that ended had its last position recorded a moment ago;
    // a song that repeats is the same object again, so look at the index.
    // A crossfade moved on that long before the end.
    if (_watchedTrack && !_countedWatched) {
        _watchedPosition += _crossfade;
    }
    [self noteWatchedTrackEnded:NO];
    [self beginWatching];
    [self changed];
}

- (void)playerSession:(PlayerSession *)session didFailToOpenItem:(NSString *)item
                error:(NSError *)error userOpened:(BOOL)userOpened
{
    // A file that vanished since the last check gets its mark at once
    for (SLTrack *t in [_items tracks]) {
        NSString *path = [t path];
        if (path != nil && ([t.location isEqual:item] || [path isEqual:item])
            && ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            t.missing = YES;
        }
    }
    [self changed];
}

#pragma mark - RadioManagerDelegate

- (void)radioManagerDidUpdateStations:(RadioManager *)manager
{
    if ([_delegate respondsToSelector:@selector(playbackStationsDidChange:)]) {
        [_delegate playbackStationsDidChange:self];
    }
}

- (void)radioManager:(RadioManager *)manager didLoadIconAtIndex:(NSUInteger)index
{
    // Only that station is drawn again, not the whole list
    if ([_delegate respondsToSelector:@selector(playback:didLoadIconOfStationAtIndex:)]) {
        [_delegate playback:self didLoadIconOfStationAtIndex:index];
    }
}

- (void)radioManagerDidChangeState:(RadioManager *)manager
{
    [self changed];
}

- (void)radioManagerDidStop:(RadioManager *)manager
{
    // Stopping forgets the address first; an episode that ran out keeps it
    BOOL ended = _streaming && !_live && [manager currentStreamURL] != nil;
    [self changed];
    if (ended && [_delegate respondsToSelector:@selector(playbackEpisodeDidEnd:)]) {
        [_delegate playbackEpisodeDidEnd:self];
    }
}

- (void)radioManager:(RadioManager *)manager didFailWithError:(NSString *)errorMessage
{
    [self changed];
}

- (void)radioManager:(RadioManager *)manager didUpdateRadioText:(NSString *)radioText
{
    if (_live) {
        _episodeShow = [radioText length] > 0 ? [radioText copy] : nil;
    }
    [self changed];
}

@end
