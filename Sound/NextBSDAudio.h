/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * What NextBSD offers the Sound pane besides the kernel's OSS mixers, as
 * plain C: Mach's headers clash with GNUstep's, so this file is compiled
 * without them and the backend only sees these functions.
 *
 *   - SettingsHelper (org.nextbsd.SettingsHelper, settingshelper.defs)
 *     chooses the output and input audiod plays to and records from. Only
 *     root may write audiod's preferences, and the helper answers the
 *     console user without a password (right org.nextbsd.settings.sound).
 *   - A userspace sound device (a virtual_oss) has no kernel mixer; its
 *     volume and mute are its control device's (<virtual_oss.h>).
 */
#ifndef NEXTBSD_AUDIO_H
#define NEXTBSD_AUDIO_H

#ifdef __cplusplus
extern "C" {
#endif

/* returned when org.nextbsd.SettingsHelper cannot be looked up */
#define NextBSDAudioHelperUnavailable 100

/* Choose audiod's output or input by its name (SoundAudiod.h). Returns
   0, a SettingsHelper status (NextBSDSettingsHelperTypes.h), or
   NextBSDAudioHelperUnavailable. */
int NextBSDAudioSetOutput(const char *name);
int NextBSDAudioSetInput(const char *name);

/* what a status from the two above means, for an error message */
const char *NextBSDAudioStatusString(int status);

/* A virtual_oss device's volume (0-100, see SoundAudiodVolumeForShift)
   and mute, through its control device ctl ("/dev/vtestA.ctl"), playing
   (output 1) or recording (output 0). Each returns 0, or -1 with errno. */
int NextBSDAudioVirtualGet(const char *ctl, int output, int *volume,
                           int *muted);
int NextBSDAudioVirtualSetVolume(const char *ctl, int output, int volume);
int NextBSDAudioVirtualSetMuted(const char *ctl, int output, int muted);

#ifdef __cplusplus
}
#endif

#endif
