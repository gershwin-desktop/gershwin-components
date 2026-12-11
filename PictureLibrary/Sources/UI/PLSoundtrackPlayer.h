/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSoundtrackPlayer_h
#define PLSoundtrackPlayer_h

#import <Foundation/Foundation.h>

/**
 * Plays a slideshow's music with Player's engine: the songs one after
 * the other, from the start again when the show lasts longer, until the
 * show ends and the music fades out.  Without a sound device it plays
 * silently and the show goes on all the same.
 */
@interface PLSoundtrackPlayer : NSObject

/// SONGS are PLSoundtrackSong; only those whose files are there play.
/// nil when none is.
- (instancetype)initWithSongs:(NSArray *)songs;

- (void)start;
- (void)pause;
- (void)resume;
/// Fades the music out over SECONDS and stops it.  The player keeps
/// itself until it is quiet, so it may be let go of at once.
- (void)fadeOutAndStopAfter:(NSTimeInterval)seconds;

/// Playing (not paused, opening or stopped).
@property (nonatomic, readonly) BOOL isPlaying;
/// How long the songs last together, as far as the library knows.
@property (nonatomic, readonly) double length;

@end

#endif /* PLSoundtrackPlayer_h */
