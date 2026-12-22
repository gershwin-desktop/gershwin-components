/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "FakeMedia.h"

@implementation FakeMedia
- (id)init
{
  self = [super init];
  unopenable = [NSMutableSet new];
  length = 100;
  gain = 1.0f;
  return self;
}
- (void)setDelegate:(id<StreamPlayerDelegate>)d { delegate = d; }
- (id<StreamPlayerDelegate>)delegate { return delegate; }
/* Like StreamPlayer, reports the outcome through the delegate; a fast
 * fake reports before returning, which the session must cope with too. */
- (void)playURL:(NSString *)url
{
  [self close];
  if ([unopenable containsObject: url])
    {
      [delegate streamPlayer: (StreamPlayer *)self didFailWithError:
        [NSError errorWithDomain: @"Fake" code: 1
                        userInfo: @{NSLocalizedDescriptionKey: @"broken"}]];
      return;
    }
  ASSIGN(openedURL, url);
  opens++;
  if (slow)
    {
      connecting = YES;
      return;
    }
  playing = YES;
  [delegate streamPlayerDidStartPlaying: (StreamPlayer *)self];
}
- (BOOL)isConnecting { return connecting; }
- (void)finishConnecting
{
  connecting = NO;
  playing = YES;
  [delegate streamPlayerDidStartPlaying: (StreamPlayer *)self];
}
- (void)failWhilePlaying
{
  playing = NO;
  [delegate streamPlayer: (StreamPlayer *)self didFailWithError:
    [NSError errorWithDomain: @"Fake" code: 2
                    userInfo: @{NSLocalizedDescriptionKey: @"connection lost"}]];
}
- (void)play { if (openedURL) { playing = YES; paused = NO; } }
- (void)pause { if (playing) paused = YES; }
- (void)stop { playing = NO; paused = NO; }
- (void)close { [self stop]; connecting = NO; DESTROY(openedURL); position = 0; closes++; }
- (float)fadeGain { return gain; }
- (void)setFadeGain:(float)g { gain = g; fadeTarget = g; fadeDuration = 0; }
/* A ramp is taken as already on its way: the gain counts as its target,
 * so a fade towards silence is not audible any more for what follows */
- (void)fadeToGain:(float)g duration:(NSTimeInterval)d { fadeTarget = g; fadeDuration = d; gain = g; }
- (void)seekToTime:(NSTimeInterval)t { position = t; }
- (NSTimeInterval)currentTime { return position; }
- (NSTimeInterval)duration { return openedURL ? length : 0; }
- (BOOL)isPlaying { return playing; }
- (BOOL)hasVideo { return NO; }
- (float)volume { return volume; }
- (void)setVolume:(float)v { volume = v; }
- (BOOL)muted { return muted; }
- (void)setMuted:(BOOL)m { muted = m; }
- (void)setPlaybackRate:(float)r { rate = r; }
- (float)playbackRate { return rate; }
- (void)finishTrack
{
  playing = NO;
  position = length;
  [delegate streamPlayerDidStop: (StreamPlayer *)self];
}
@end
