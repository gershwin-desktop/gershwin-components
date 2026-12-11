/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLLoudness.m - measuring how loud a song is, the gain that levels it
 * and the loudness its tags tell.  Headless. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "SLLoudness.h"
#import "SLEqualizer.h"
#import "SLTrack.h"

/* Feeds seconds of a stereo sine at that peak level (dBFS) */
static void feedTone(SLLoudnessMeter *meter, int rate, double seconds, double dBFS, double frequency)
{
  int frames = (int)(rate * seconds);
  int16_t *s = malloc(frames * 2 * sizeof(int16_t));
  double amplitude = 32767.0 * pow(10.0, dBFS / 20.0);
  int i;
  for (i = 0; i < frames; i++)
    {
      int16_t v = (int16_t)lrint(amplitude * sin(2.0 * M_PI * frequency * i / rate));
      s[i * 2] = v;
      s[i * 2 + 1] = v;
    }
  [meter addSamples: s frames: frames];
  free(s);
}

static void feedSilence(SLLoudnessMeter *meter, int rate, double seconds)
{
  int frames = (int)(rate * seconds);
  int16_t *s = calloc(frames * 2, sizeof(int16_t));
  [meter addSamples: s frames: frames];
  free(s);
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("measuring")
    SLLoudnessMeter *m = [[[SLLoudnessMeter alloc] initWithSampleRate: 48000] autorelease];
    PASS(isnan([m integratedLoudness]), "nothing heard has no loudness");
    feedSilence(m, 48000, 2.0);
    PASS(isnan([m integratedLoudness]), "nor has silence");

    m = [[[SLLoudnessMeter alloc] initWithSampleRate: 48000] autorelease];
    feedTone(m, 48000, 5.0, -23.0, 1000);
    double l = [m integratedLoudness];
    PASS(fabs(l + 23.0) < 0.2, "a 1 kHz tone at -23 dBFS in both channels is -23 LUFS (%.2f)", l);

    m = [[[SLLoudnessMeter alloc] initWithSampleRate: 44100] autorelease];
    feedTone(m, 44100, 5.0, -23.0, 1000);
    l = [m integratedLoudness];
    PASS(fabs(l + 23.0) < 0.2, "the same at 44.1 kHz (%.2f)", l);

    m = [[[SLLoudnessMeter alloc] initWithSampleRate: 44100] autorelease];
    feedTone(m, 44100, 5.0, -23.0, 1000);
    feedSilence(m, 44100, 5.0);
    l = [m integratedLoudness];
    PASS(fabs(l + 23.0) < 0.2, "silence between songs does not make one quieter (%.2f)", l);

    m = [[[SLLoudnessMeter alloc] initWithSampleRate: 44100] autorelease];
    feedTone(m, 44100, 5.0, -23.0, 1000);
    feedTone(m, 44100, 5.0, -50.0, 1000);
    l = [m integratedLoudness];
    PASS(fabs(l + 23.0) < 0.2, "nor does a passage far quieter than the rest (%.2f)", l);

    m = [[[SLLoudnessMeter alloc] initWithSampleRate: 44100] autorelease];
    feedTone(m, 44100, 5.0, -23.0, 30);
    l = [m integratedLoudness];
    PASS(l < -26.0, "deep bass counts for less, as the ear hears it (%.2f)", l);
    m = [[[SLLoudnessMeter alloc] initWithSampleRate: 44100] autorelease];
    feedTone(m, 44100, 5.0, -23.0, 4000);
    l = [m integratedLoudness];
    PASS(l > -22.0 && l < -18.0, "and the upper range for more (%.2f)", l);
  END_SET("measuring")

  START_SET("leveling")
    PASS(SLLevelingGainForLoudness(NAN) == 0.0, "a song not measured is left alone");
    PASS(fabs(SLLevelingGainForLoudness(-10.0) - (SLLoudnessTarget + 10.0)) < 0.001,
         "a loud song is turned down to the target");
    PASS(SLLevelingGainForLoudness(-40.0) == 6.0, "a very quiet one is lifted only so far");
    PASS(SLLevelingGainForLoudness(10.0) == -15.0, "and the cut has its limit too");

    SLTrack *t = [[SLTrack new] autorelease];
    PASS(SLGainOfTrack(t, YES) == 0.0f, "leveling leaves a song not measured alone");
    t.loudness = SLStoredLoudness(-10.0);
    PASS(fabsf(SLGainOfTrack(t, YES) + 6.0f) < 0.01f, "it turns a measured loud song down");
    PASS(SLGainOfTrack(t, NO) == 0.0f, "only while it is on");
    t.volumeAdjustment = -128;
    PASS(fabsf(SLGainOfTrack(t, YES) + 12.0f) < 0.1f, "the song's own adjustment adds to it");
  END_SET("leveling")

  START_SET("what is stored and what tags tell")
    PASS(SLStoredLoudness(-14.236) == -1424, "loudness is kept in hundredths");
    PASS(SLStoredLoudness(0.001) == -1, "0 LUFS is not mistaken for not measured");
    PASS(SLStoredLoudness(NAN) == 0 && SLStoredLoudness(-INFINITY) == 0, "nothing measured is 0");
    SLTrack *t = [[SLTrack new] autorelease];
    PASS(isnan(SLLoudnessOfTrack(t)), "a new song is not measured");
    t.loudness = -1424;
    PASS(fabs(SLLoudnessOfTrack(t) + 14.24) < 0.001, "a measured one gives it back");

    NSDictionary *rg = [NSDictionary dictionaryWithObject: @"-6.50 dB" forKey: @"REPLAYGAIN_TRACK_GAIN"];
    PASS(fabs(SLLoudnessFromTags(rg) + 11.5) < 0.001, "ReplayGain tags tell the loudness");
    NSDictionary *r128 = [NSDictionary dictionaryWithObject: @"-512" forKey: @"R128_TRACK_GAIN"];
    PASS(fabs(SLLoudnessFromTags(r128) + 21.0) < 0.001, "so do R128 ones");
    NSDictionary *junk = [NSDictionary dictionaryWithObject: @"loud" forKey: @"replaygain_track_gain"];
    PASS(isnan(SLLoudnessFromTags(junk)) && isnan(SLLoudnessFromTags([NSDictionary dictionary])),
         "nothing usable tells nothing");
  END_SET("what is stored and what tags tell")

  [arp release];
  return 0;
}
