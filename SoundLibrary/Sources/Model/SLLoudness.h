/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLoudness_h
#define SLLoudness_h

#import <Foundation/Foundation.h>

@class SLTrack;

/// The loudness every song is brought to when loudness leveling is on,
/// in LUFS.
extern const double SLLoudnessTarget;

/**
 * Measures how loud a recording sounds, the way broadcasters do (ITU-R
 * BS.1770): the channels are weighted the way the ear hears them, cut
 * into 400 ms blocks, and the quiet blocks are left out before the
 * average is taken.  Fed interleaved stereo 16-bit samples.
 */
@interface SLLoudnessMeter : NSObject

- (instancetype)initWithSampleRate:(int)rate;
- (void)addSamples:(const int16_t *)samples frames:(int)frames;
/// In LUFS; NAN while nothing above silence has been heard.
- (double)integratedLoudness;

@end

/// The gain, in dB, that brings a song of that loudness (LUFS) to the
/// target, held to what can be done without much clipping.
double SLLevelingGainForLoudness(double lufs);

/// A song's loudness from its ReplayGain or R128 tags (keyed as FFmpeg
/// names them), in LUFS; NAN if they say nothing.
double SLLoudnessFromTags(NSDictionary *tags);

/// What SLTrack's loudness stores (hundredths of LUFS, 0 for not known)
/// and back.
NSInteger SLStoredLoudness(double lufs);
double SLLoudnessOfTrack(SLTrack *track);

#endif /* SLLoudness_h */
