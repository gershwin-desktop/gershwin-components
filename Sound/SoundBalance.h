/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Balance as the left and right levels of a stereo mixer control, the one
 * way both ALSA and OSS can keep it. Levels are percents (0-100); a balance
 * is 0.0 for full left, 0.5 for the middle and 1.0 for full right. The
 * louder channel keeps the volume and the other one is turned down, so
 * moving the balance never makes the sound louder.
 */
#ifndef SOUND_BALANCE_H
#define SOUND_BALANCE_H

#ifdef __cplusplus
extern "C" {
#endif

/* the balance two channel levels give (0.5 when both are silent) */
float SoundBalanceOfLevels(int left, int right);

/* the channel levels for a volume (the louder channel) and a balance */
void SoundLevelsForBalance(int level, float balance, int *left, int *right);

/*
 * The percents of the left and right channel in what "amixer sget" prints
 * ("Front Left: Playback 45 [70%] [-11.25dB] [on]"). Returns 2 for a stereo
 * control, 1 for a mono one (both set to its level) and 0 when it finds none.
 */
int SoundParseChannelPercents(const char *text, int *left, int *right);

#ifdef __cplusplus
}
#endif

#endif
