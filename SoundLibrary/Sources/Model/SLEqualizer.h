/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLEqualizer_h
#define SLEqualizer_h

#import <Foundation/Foundation.h>
#import "StreamPlayer.h"

@class SLTrack;

/// Ten bands, an octave apart, from 32 Hz to 16 kHz.
#define SLEqualizerBandCount 10
/// The centre of each band, in Hz.
extern const float SLEqualizerBandFrequencies[SLEqualizerBandCount];
/// How far a band or the preamp goes either way, in dB.
extern const float SLEqualizerRange;

/**
 * A setting of the equalizer: a gain for each band and a preamp, in dB.
 */
@interface SLEqualizerPreset : NSObject <NSCopying>

@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) float preamp;

- (instancetype)initWithName:(NSString *)name preamp:(float)preamp
                       bands:(const float *)bands;
- (float)gainOfBand:(NSUInteger)band;
/// Clamped to the range.
- (void)setGain:(float)gain ofBand:(NSUInteger)band;
/// Every band at 0 dB, the preamp too.
- (BOOL)isFlat;

/// What is stored in the user's defaults: {Name, Preamp, Bands}.
- (NSDictionary *)propertyList;
/// nil when the list is not a preset.
+ (instancetype)presetWithPropertyList:(id)plist;

/// The presets that come with the application, "Flat" first.
+ (NSArray *)builtInPresets;
/// The preset of that name: the user's first, then the built-in ones.
+ (SLEqualizerPreset *)presetNamed:(NSString *)name userPresets:(NSArray *)userPresets;

@end

/**
 * Shapes what one player plays: the equalizer, then a gain for the song
 * (its volume adjustment and its loudness leveling).  Set from the main
 * thread; the player runs it on its playback thread.
 */
@interface SLSoundShaper : NSObject <StreamPlayerAudioProcessor>

/// nil or a flat preset: the equalizer does nothing.
@property (copy) SLEqualizerPreset *preset;
/// In dB.
@property (assign) float gain;

/// The linear factor -gain stands for, clamped against runaway values.
+ (float)factorForDecibels:(float)dB;

@end

/// The gain a song plays at, in dB: its volume adjustment, where -100%
/// is silence and +100% twice as loud, and with leveling the gain that
/// brings its measured loudness to the target.
float SLGainOfTrack(SLTrack *track, BOOL leveling);

#endif /* SLEqualizer_h */
