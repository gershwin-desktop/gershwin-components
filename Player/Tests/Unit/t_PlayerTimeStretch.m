/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PlayerTimeStretch.m - playing faster or slower without changing the
 * pitch: the sound gets shorter or longer by the speed, a tone keeps its
 * frequency, normal speed passes the samples through unchanged, and a
 * reset forgets what was held.  Pure computation, headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <math.h>
#include "../../PlayerTimeStretch.h"

static const int kRate = 44100;

/* Interleaved stereo 16-bit sine of the given frequency */
static int16_t *sine(double frequency, int frames)
{
  int16_t *samples = malloc(sizeof(int16_t) * 2 * frames);
  int i;
  for (i = 0; i < frames; i++)
    {
      int16_t v = (int16_t)(12000.0 * sin(2.0 * M_PI * frequency * i / kRate));
      samples[2 * i] = v;
      samples[2 * i + 1] = v;
    }
  return samples;
}

/* Runs the input through in blocks of the given size, as decoded frames
 * arrive; returns the frames that came out and the output in *out. */
static int stretch(PlayerTimeStretch *ts, const int16_t *in, int frames, int block,
                   float speed, int16_t **out)
{
  int16_t *all = NULL;
  int total = 0;
  int16_t *buffer = NULL;
  int capacity = 0;
  int done;
  for (done = 0; done < frames; done += block)
    {
      int n = MIN(block, frames - done);
      int made = PlayerTimeStretchProcess(ts, in + 2 * done, n, speed, &buffer, &capacity);
      all = realloc(all, sizeof(int16_t) * 2 * (total + made + 1));
      memcpy(all + 2 * total, buffer, sizeof(int16_t) * 2 * made);
      total += made;
    }
  free(buffer);
  *out = all;
  return total;
}

/* Frequency from the rising zero crossings of the left channel, skipping
 * the first tenth where the stretcher fills its window */
static double frequencyOf(const int16_t *samples, int frames)
{
  int first = -1, last = -1, crossings = 0;
  int i;
  for (i = frames / 10 + 1; i < frames; i++)
    {
      if (samples[2 * (i - 1)] < 0 && samples[2 * i] >= 0)
        {
          if (first < 0)
            {
              first = i;
            }
          else
            {
              crossings++;
            }
          last = i;
        }
    }
  if (crossings == 0)
    {
      return 0;
    }
  return (double)crossings * kRate / (last - first);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  int frames = kRate * 3;
  int16_t *tone = sine(440.0, frames);
  /* Also gives the file the constant string GNU ld needs to link a test
     (AGENTS.md). */
  NSLog(@"Stretching a 440 Hz tone of three seconds");

  START_SET("Normal speed")
    PlayerTimeStretch ts;
    PlayerTimeStretchInit(&ts, kRate);
    int16_t *out = NULL;
    int made = stretch(&ts, tone, frames, 1152, 1.0f, &out);
    PASS(made == frames, "at normal speed every frame comes out");
    PASS(memcmp(out, tone, sizeof(int16_t) * 2 * frames) == 0,
         "and the samples are passed through unchanged");
    free(out);
    PlayerTimeStretchFree(&ts);
  END_SET("Normal speed")

  float speeds[] = { 0.5f, 1.5f, 2.0f, 3.0f };
  int s;
  for (s = 0; s < 4; s++)
    {
      PlayerTimeStretch ts;
      PlayerTimeStretchInit(&ts, kRate);
      int16_t *out = NULL;
      int made = stretch(&ts, tone, frames, 1024, speeds[s], &out);
      double expected = frames / speeds[s];
      PASS(fabs(made - expected) < 0.05 * expected,
           "at %.1fx the sound lasts the length divided by the speed (%d of %.0f frames)",
           speeds[s], made, expected);
      double f = frequencyOf(out, made);
      PASS(fabs(f - 440.0) < 440.0 * 0.03,
           "at %.1fx a 440 Hz tone keeps its pitch (%.1f Hz)", speeds[s], f);
      free(out);
      PlayerTimeStretchFree(&ts);
    }

  START_SET("Reset and switching back")
    PlayerTimeStretch ts;
    PlayerTimeStretchInit(&ts, kRate);
    int16_t *buffer = NULL;
    int capacity = 0;
    PlayerTimeStretchProcess(&ts, tone, 1000, 2.0f, &buffer, &capacity);
    PASS(PlayerTimeStretchHeldFrames(&ts) > 0, "a faster speed holds some sound back");
    PlayerTimeStretchReset(&ts);
    PASS(PlayerTimeStretchHeldFrames(&ts) == 0, "a reset (a seek) forgets it");
    PlayerTimeStretchProcess(&ts, tone, 1000, 2.0f, &buffer, &capacity);
    int made = PlayerTimeStretchProcess(&ts, tone, 500, 1.0f, &buffer, &capacity);
    PASS(made >= 500 && PlayerTimeStretchHeldFrames(&ts) == 0,
         "going back to normal speed lets out what was held");
    free(buffer);
    PlayerTimeStretchFree(&ts);
  END_SET("Reset and switching back")

  free(tone);
  [arp release];
  return 0;
}
