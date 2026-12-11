/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLEqualizer.m - the equalizer presets and what the sound shaper does
 * to a tone: each band lifts and cuts its own frequencies, the gain
 * scales, flat leaves the samples alone.  Headless. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "SLEqualizer.h"
#import "SLTrack.h"

#define RATE 44100
#define FRAMES 8820

/* A stereo sine of that frequency, at a quarter of full scale */
static void fillTone(int16_t *samples, double frequency)
{
  int i;
  for (i = 0; i < FRAMES; i++)
    {
      int16_t v = (int16_t)lrint(8000.0 * sin(2.0 * M_PI * frequency * i / RATE));
      samples[i * 2] = v;
      samples[i * 2 + 1] = v;
    }
}

/* The level of the left channel after the filters settled, in dB
 * against the tone as made */
static double levelAfter(SLSoundShaper *shaper, double frequency)
{
  int16_t *samples = malloc(FRAMES * 2 * sizeof(int16_t));
  double sum = 0;
  int i, n = 0;
  fillTone(samples, frequency);
  [shaper processSamples: samples frames: FRAMES sampleRate: RATE];
  for (i = FRAMES / 2; i < FRAMES; i++, n++)
    {
      sum += (double)samples[i * 2] * samples[i * 2];
    }
  free(samples);
  return 20.0 * log10(sqrt(sum / n) / (8000.0 / sqrt(2.0)));
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("presets")
    NSArray *builtIn = [SLEqualizerPreset builtInPresets];
    PASS([builtIn count] >= 20, "there are presets to choose from (%lu)",
         (unsigned long)[builtIn count]);
    PASS([[[builtIn objectAtIndex: 0] name] isEqual: @"Flat"]
         && [[builtIn objectAtIndex: 0] isFlat], "the first one is flat");
    BOOL inRange = YES;
    NSMutableSet *names = [NSMutableSet set];
    for (SLEqualizerPreset *p in builtIn)
      {
        NSUInteger b;
        [names addObject: [p name]];
        for (b = 0; b < SLEqualizerBandCount; b++)
          {
            if (fabsf([p gainOfBand: b]) > SLEqualizerRange)
              inRange = NO;
          }
      }
    PASS(inRange && [names count] == [builtIn count], "they stay in range and have their own names");

    SLEqualizerPreset *mine = [[[builtIn objectAtIndex: 3] copy] autorelease];
    [mine setName: @"Mine"];
    [mine setGain: 40 ofBand: 2];
    [mine setPreamp: -3.5f];
    PASS([mine gainOfBand: 2] == SLEqualizerRange, "a band stops at the end of its range");
    SLEqualizerPreset *back = [SLEqualizerPreset presetWithPropertyList: [mine propertyList]];
    PASS([back isEqual: mine], "a preset comes back from what is stored");
    NSDictionary *shortList = [NSDictionary dictionaryWithObjectsAndKeys:
      @"x", @"Name", [NSArray arrayWithObject: @1], @"Bands", nil];
    PASS([SLEqualizerPreset presetWithPropertyList: shortList] == nil
         && [SLEqualizerPreset presetWithPropertyList: @"junk"] == nil,
         "what is not a preset is refused");

    SLEqualizerPreset *rock = [[[SLEqualizerPreset presetNamed: @"Rock" userPresets: nil] copy] autorelease];
    PASS(rock != nil && [SLEqualizerPreset presetNamed: @"Nope" userPresets: nil] == nil,
         "presets are found by name");
    [rock setGain: 0 ofBand: 0];
    PASS([SLEqualizerPreset presetNamed: @"Rock" userPresets: [NSArray arrayWithObject: rock]] == rock,
         "a preset of the user's comes before a built-in one of that name");
  END_SET("presets")

  START_SET("shaping the sound")
    SLSoundShaper *shaper = [[SLSoundShaper new] autorelease];
    int16_t *samples = malloc(FRAMES * 2 * sizeof(int16_t));
    int16_t *tone = malloc(FRAMES * 2 * sizeof(int16_t));
    fillTone(tone, 1000);
    memcpy(samples, tone, FRAMES * 2 * sizeof(int16_t));
    [shaper processSamples: samples frames: FRAMES sampleRate: RATE];
    PASS(memcmp(samples, tone, FRAMES * 2 * sizeof(int16_t)) == 0,
         "without a preset or a gain the samples stay as they are");
    [shaper setPreset: [SLEqualizerPreset presetNamed: @"Flat" userPresets: nil]];
    memcpy(samples, tone, FRAMES * 2 * sizeof(int16_t));
    [shaper processSamples: samples frames: FRAMES sampleRate: RATE];
    PASS(memcmp(samples, tone, FRAMES * 2 * sizeof(int16_t)) == 0, "nor with the flat one");
    free(samples);
    free(tone);

    [shaper setGain: -6.0f];
    double l = levelAfter(shaper, 1000);
    PASS(fabs(l + 6.0) < 0.1, "a gain of -6 dB comes out at -6 dB (%.2f)", l);
    [shaper setGain: 0];

    SLEqualizerPreset *p = [[[SLEqualizerPreset alloc] initWithName: @"t" preamp: 0 bands: NULL] autorelease];
    [p setGain: 12 ofBand: 5];
    [shaper setPreset: p];
    l = levelAfter(shaper, 1000);
    PASS(fabs(l - 12.0) < 0.5, "a band lifts its own frequency by its gain (%.2f)", l);
    l = levelAfter(shaper, 8000);
    PASS(fabs(l) < 1.0, "and leaves one three octaves away nearly alone (%.2f)", l);
    [p setGain: -12 ofBand: 5];
    [shaper setPreset: p];
    l = levelAfter(shaper, 1000);
    PASS(fabs(l + 12.0) < 0.5, "a cut lowers it (%.2f)", l);
    [p setGain: 0 ofBand: 5];
    [p setPreamp: -6];
    [shaper setPreset: p];
    l = levelAfter(shaper, 1000);
    PASS(fabs(l + 6.0) < 0.1, "the preamp scales everything (%.2f)", l);

    [p setPreamp: 0];
    [p setGain: 12 ofBand: 9];
    [shaper setPreset: p];
    int16_t quiet[2 * 512];
    int i;
    BOOL bounded = YES;
    for (i = 0; i < 2 * 512; i++)
      quiet[i] = (i / 2) % 2 ? 20000 : -20000;
    /* 16 kHz is out of reach at 22.05 kHz: the shaper must not run away */
    [shaper processSamples: quiet frames: 512 sampleRate: 22050];
    for (i = 0; i < 2 * 512; i++)
      if (abs(quiet[i]) > 20001)
        bounded = NO;
    PASS(bounded, "a band above what the rate can carry is left out");

    [p setGain: 0 ofBand: 9];
    [p setGain: 12 ofBand: 0];
    [p setGain: 12 ofBand: 1];
    [shaper setPreset: p];
    [shaper setGain: 12];
    int16_t loud[2 * 4410];
    for (i = 0; i < 2 * 4410; i++)
      loud[i] = (int16_t)lrint(30000.0 * sin(2.0 * M_PI * 50 * (i / 2) / RATE));
    [shaper processSamples: loud frames: 4410 sampleRate: RATE];
    BOOL clipped = NO;
    for (i = 0; i < 2 * 4410; i++)
      if (loud[i] == 32767 || loud[i] == -32768)
        clipped = YES;
    PASS(clipped, "what goes beyond full scale is held at it rather than wrapping round");
    PASS([SLSoundShaper factorForDecibels: NAN] == 1.0f
         && [SLSoundShaper factorForDecibels: 1000] < 16.0f,
         "a gain that makes no sense does no harm");
  END_SET("shaping the sound")

  START_SET("a song's own gain")
    SLTrack *t = [[SLTrack new] autorelease];
    PASS(SLGainOfTrack(t, NO) == 0.0f, "a song without adjustment plays as it is");
    [t setVolumeAdjustment: 255];
    PASS(fabsf(SLGainOfTrack(t, NO) - 6.02f) < 0.05f, "+100%% is twice as loud");
    [t setVolumeAdjustment: -128];
    PASS(fabsf(SLGainOfTrack(t, NO) + 6.0f) < 0.1f, "-50%% is half as loud");
    [t setVolumeAdjustment: -255];
    PASS(SLGainOfTrack(t, NO) <= -60.0f, "-100%% is silent");
    PASS(SLGainOfTrack(nil, YES) == 0.0f, "no song, no change");
  END_SET("a song's own gain")

  [arp release];
  return 0;
}
