/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSoundtrackPlayer.h"
#import "PLSoundtrackLibrary.h"
#import "PlayerSession.h"
#import "StreamPlayer.h"

/// Pausing and going on again fade this long, so the music never stops
/// with a click.
static const NSTimeInterval kPauseFadeSeconds = 0.4;

@interface PLSoundtrackPlayer () <PlayerSessionDelegate>
@end

@implementation PLSoundtrackPlayer {
    NSArray *_paths;
    StreamPlayer *_player;
    PlayerSession *_session;
    BOOL _stopping;
}

- (instancetype)initWithSongs:(NSArray *)songs
{
    NSArray *playable = PLSoundtrackPlayableSongs(songs);
    if ([playable count] == 0) {
        return nil;
    }
    self = [super init];
    if (self) {
        _paths = [playable valueForKey:@"path"];
        _length = PLSoundtrackLength(playable);
        _player = [[StreamPlayer alloc] init];
        _session = [[PlayerSession alloc] initWithMedia:_player];
        [_session setDelegate:self];
        [_session setFadeDuration:kPauseFadeSeconds];
        // A song that ends goes straight into the next, as on the album
        [_session setCrossfadeDuration:0];
    }
    return self;
}

- (void)dealloc
{
    [_session setDelegate:nil];
}

- (void)start
{
    [_session playItems:_paths fromIndex:0];
    // A show longer than the music hears it again from the start
    [[_session playlist] setRepeat:YES];
}

- (BOOL)isPlaying
{
    return [_session state] == PlayerPlaybackPlaying;
}

- (void)pause
{
    PlayerPlaybackState state = [_session state];
    if (state == PlayerPlaybackPlaying || (state == PlayerPlaybackOpening && ![_session isPausePending])) {
        [_session togglePlayPause];
    }
}

- (void)resume
{
    PlayerPlaybackState state = [_session state];
    if (state == PlayerPlaybackPaused || (state == PlayerPlaybackOpening && [_session isPausePending])) {
        [_session togglePlayPause];
    }
}

- (void)fadeOutAndStopAfter:(NSTimeInterval)seconds
{
    if (_stopping) {
        return;
    }
    _stopping = YES;
    [[_session playlist] setRepeat:NO];
    [[_session media] fadeToGain:0 duration:seconds];
    // The timer holds the player until the fade is over
    PLSoundtrackPlayer *keep = self;
    [NSTimer scheduledTimerWithTimeInterval:seconds + 0.1 target:keep selector:@selector(finishFade:)
                                   userInfo:nil repeats:NO];
}

- (void)finishFade:(NSTimer *)timer
{
    [_session stop];
    [_session setDelegate:nil];
}

#pragma mark - PlayerSessionDelegate

- (void)playerSessionDidChangeState:(PlayerSession *)session
{
    NSDebugLLog(@"PictureLibrary", @"Soundtrack %@: %@", [self isPlaying] ? @"playing" : @"not playing",
                [[session playlist] currentItem]);
}

- (void)playerSession:(PlayerSession *)session didFailToOpenItem:(NSString *)item error:(NSError *)error
           userOpened:(BOOL)userOpened
{
    // The session goes on with the next song by itself
    NSLog(@"PictureLibrary: the song %@ cannot be played: %@", item, [error localizedDescription]);
}

@end
