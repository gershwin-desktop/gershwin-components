/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastPlaybackMemory.h"
#import "PlayerResumeStore.h"
#import "PodcastEpisode.h"

static const NSTimeInterval kNoteEvery = 10;
static const NSTimeInterval kWriteEvery = 30;

@implementation PodcastPlaybackMemory

- (instancetype)initWithStore:(PlayerResumeStore *)store
{
    if ((self = [super init])) {
        _store = [store retain];
    }
    return self;
}

- (void)dealloc
{
    [_store release];
    [_key release];
    [_written release];
    [super dealloc];
}

- (NSTimeInterval)startEpisode:(PodcastEpisode *)episode duration:(NSTimeInterval)duration atDate:(NSDate *)now
{
    [_key release];
    _key = [PodcastResumeKey(episode) copy];
    [_written release];
    _written = nil;
    _countedPlayed = NO;
    PodcastMigrateResumeMemory(_store, episode);
    _noted = PodcastResumePosition(_store, _key, duration, now);
    return _noted;
}

- (BOOL)noteState:(PlayerPlaybackState)state position:(NSTimeInterval)position
         duration:(NSTimeInterval)duration atDate:(NSDate *)now
{
    BOOL playing = state == PlayerPlaybackPlaying;
    BOOL paused = state == PlayerPlaybackPaused;
    // While it opens or after it stopped the position means nothing
    if (_key == nil || (!playing && !paused) || position <= 0) {
        if (!playing && !paused && [_store isDirty]) {
            [_store save];
        }
        return NO;
    }
    if (playing && fabs(position - _noted) < kNoteEvery) {
        return NO;
    }
    if (paused && position == _noted && ![_store isDirty]) {
        return NO;
    }
    _noted = position;
    [_store setPosition:position forKey:_key atDate:now];
    if (paused || _written == nil || [now timeIntervalSinceDate:_written] > kWriteEvery) {
        [_store save];
        [_written release];
        _written = [now retain];
    }
    if (!_countedPlayed && PodcastPositionCountsAsPlayed(position, duration)) {
        _countedPlayed = YES;
        return YES;
    }
    return NO;
}

- (void)episodeEnded
{
    if (_key) {
        [_store forgetKey:_key];
        [_store save];
    }
    [_key release];
    _key = nil;
}

- (void)noteBeforeQuittingState:(PlayerPlaybackState)state position:(NSTimeInterval)position
{
    if (_key && (state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused) && position > 0) {
        [_store setPosition:position forKey:_key];
    }
    [_store save];
}

@end
