/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerTimeStretch_h
#define PlayerTimeStretch_h

/*
 * Plays interleaved stereo 16-bit sound faster or slower without changing
 * its pitch, by overlap-add of short segments: each segment is taken from
 * the input as far along as the speed says and joined to the previous one
 * at the offset (within a small window) where the two match best, so the
 * joins do not click or warble on speech.
 *
 * Header only, in plain C, so that every program that builds Player's
 * StreamPlayer from its sources gets it without another file to compile.
 * One instance per stream, used by the playback thread alone.
 */

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int rate;
    int sequence;       // frames of each segment
    int overlap;        // frames crossfaded with the previous segment
    int seekWindow;     // offsets tried for the best join
    int16_t *input;     // frames held, waiting for a segment to be full
    int inputCount;
    int inputCapacity;
    int16_t *tail;      // the end of the last segment, to be joined
    int hasTail;
    double skipCarry;   // the fraction of a frame the speed left over
} PlayerTimeStretch;

// Speeds this close to 1 pass the sound through untouched
#define PLAYER_TIME_STRETCH_NORMAL_TOLERANCE 0.005f

static inline void PlayerTimeStretchInit(PlayerTimeStretch *ts, int rate)
{
    memset(ts, 0, sizeof(*ts));
    ts->rate = rate > 0 ? rate : 44100;
    // About what speech needs: segments long enough for a pitch period
    // of a low voice, joins short enough not to smear consonants
    ts->sequence = ts->rate * 40 / 1000;
    ts->overlap = ts->rate * 10 / 1000;
    ts->seekWindow = ts->rate * 15 / 1000;
    if (ts->overlap < 1) {
        ts->overlap = 1;
    }
    if (ts->sequence <= 2 * ts->overlap) {
        ts->sequence = 2 * ts->overlap + 1;
    }
    if (ts->seekWindow < 1) {
        ts->seekWindow = 1;
    }
    ts->tail = (int16_t *)calloc((size_t)ts->overlap * 2, sizeof(int16_t));
}

static inline void PlayerTimeStretchFree(PlayerTimeStretch *ts)
{
    free(ts->input);
    free(ts->tail);
    memset(ts, 0, sizeof(*ts));
}

/// Forgets what is held: after a seek it belongs to another place.
static inline void PlayerTimeStretchReset(PlayerTimeStretch *ts)
{
    ts->inputCount = 0;
    ts->hasTail = 0;
    ts->skipCarry = 0;
}

/// Frames taken in that have not come out yet.
static inline int PlayerTimeStretchHeldFrames(const PlayerTimeStretch *ts)
{
    return ts->inputCount + (ts->hasTail ? ts->overlap : 0);
}

static inline int PlayerTimeStretchReserve(int16_t **buffer, int *capacity, int frames)
{
    if (*capacity >= frames) {
        return 1;
    }
    int16_t *grown = (int16_t *)realloc(*buffer, sizeof(int16_t) * 2 * (size_t)frames);
    if (!grown) {
        return 0;
    }
    *buffer = grown;
    *capacity = frames;
    return 1;
}

// How well the frames at `candidate` continue the tail: their correlation,
// normalized by the candidate's energy so that loud passages do not win
// for being loud
static inline double PlayerTimeStretchMatch(const PlayerTimeStretch *ts, const int16_t *candidate)
{
    double cross = 0, energy = 0;
    int i;
    for (i = 0; i < ts->overlap; i++) {
        double a = (double)ts->tail[2 * i] + ts->tail[2 * i + 1];
        double b = (double)candidate[2 * i] + candidate[2 * i + 1];
        cross += a * b;
        energy += b * b;
    }
    return energy > 0 ? cross / sqrt(energy) : 0;
}

static inline int PlayerTimeStretchBestOffset(const PlayerTimeStretch *ts)
{
    int best = 0;
    double bestMatch = -INFINITY;
    int k;
    for (k = 0; k < ts->seekWindow; k++) {
        double match = PlayerTimeStretchMatch(ts, ts->input + 2 * k);
        if (match > bestMatch) {
            bestMatch = match;
            best = k;
        }
    }
    return best;
}

/// Takes `frames` frames of input and writes what is ready into *out
/// (grown as needed, *capacity in frames); returns the frames written.
/// The speed may change from call to call; at normal speed what was held
/// comes out first, then the input unchanged.
static inline int PlayerTimeStretchProcess(PlayerTimeStretch *ts, const int16_t *in, int frames,
                                           float speed, int16_t **out, int *capacity)
{
    int written = 0;
    if (frames < 0) {
        frames = 0;
    }
    if (fabsf(speed - 1.0f) < PLAYER_TIME_STRETCH_NORMAL_TOLERANCE || !(speed > 0)) {
        int held = PlayerTimeStretchHeldFrames(ts);
        if (!PlayerTimeStretchReserve(out, capacity, held + frames)) {
            return 0;
        }
        if (ts->hasTail) {
            memcpy(*out, ts->tail, sizeof(int16_t) * 2 * (size_t)ts->overlap);
            written = ts->overlap;
        }
        if (ts->inputCount > 0) {
            memcpy(*out + 2 * written, ts->input, sizeof(int16_t) * 2 * (size_t)ts->inputCount);
            written += ts->inputCount;
        }
        PlayerTimeStretchReset(ts);
        if (frames > 0) {
            memcpy(*out + 2 * written, in, sizeof(int16_t) * 2 * (size_t)frames);
            written += frames;
        }
        return written;
    }

    if (!PlayerTimeStretchReserve(&ts->input, &ts->inputCapacity, ts->inputCount + frames)) {
        return 0;
    }
    if (frames > 0) {
        memcpy(ts->input + 2 * ts->inputCount, in, sizeof(int16_t) * 2 * (size_t)frames);
        ts->inputCount += frames;
    }

    int plain = ts->sequence - 2 * ts->overlap;
    int perSegment = ts->sequence - ts->overlap;
    // How far the input moves on for each segment that comes out
    double skip = (double)perSegment * speed;
    int needed = ts->seekWindow + ts->sequence;
    if ((int)ceil(skip) > needed) {
        needed = (int)ceil(skip);
    }

    while (ts->inputCount >= needed) {
        if (!PlayerTimeStretchReserve(out, capacity, written + perSegment)) {
            break;
        }
        int16_t *dest = *out + 2 * written;
        int k = 0;
        if (!ts->hasTail) {
            memcpy(dest, ts->input, sizeof(int16_t) * 2 * (size_t)ts->overlap);
        } else {
            k = PlayerTimeStretchBestOffset(ts);
            const int16_t *join = ts->input + 2 * k;
            int i;
            for (i = 0; i < ts->overlap; i++) {
                double w = (double)(i + 1) / (ts->overlap + 1);
                dest[2 * i] = (int16_t)lrint(ts->tail[2 * i] * (1.0 - w) + join[2 * i] * w);
                dest[2 * i + 1] = (int16_t)lrint(ts->tail[2 * i + 1] * (1.0 - w) + join[2 * i + 1] * w);
            }
        }
        memcpy(dest + 2 * ts->overlap, ts->input + 2 * (k + ts->overlap),
               sizeof(int16_t) * 2 * (size_t)plain);
        memcpy(ts->tail, ts->input + 2 * (k + ts->sequence - ts->overlap),
               sizeof(int16_t) * 2 * (size_t)ts->overlap);
        ts->hasTail = 1;
        written += perSegment;

        ts->skipCarry += skip;
        int advance = (int)ts->skipCarry;
        ts->skipCarry -= advance;
        if (advance > ts->inputCount) {
            advance = ts->inputCount;
        }
        memmove(ts->input, ts->input + 2 * advance,
                sizeof(int16_t) * 2 * (size_t)(ts->inputCount - advance));
        ts->inputCount -= advance;
    }
    return written;
}

#endif /* PlayerTimeStretch_h */
