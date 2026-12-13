/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * NextBSD's audiod (the system mixer behind /dev/dsp, see audiod(8)) names
 * every sound device by its /dev/sndstat description, with " #2", " #3"
 * added for the second and third alike, because pcm numbers change as USB
 * devices come and go. The output and input it is told to use, and the ones
 * it reports in /var/run/audiod.plist, are such names, so the pane has to
 * name devices exactly as audiod does. This is that naming, kept free of
 * Foundation and of NextBSD's headers so it is tested on every system.
 *
 * bluetoothd plays to a headset through a virtual_oss of its own
 * ("dsp.btN"), which audiod names after the headset, from what bluetoothd
 * publishes in the dynamic store (State:/Bluetooth/Device/<id>/Audio and
 * State:/Bluetooth/Device/<id>); scutil prints those.
 *
 * Also here: the volume steps of a virtual_oss device, whose gain is a
 * power of two (a shift, 6 dB per step).
 */
#ifndef SOUND_AUDIOD_H
#define SOUND_AUDIOD_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SoundAudiodMaxDevices 32

typedef struct
{
  char ident[32];		/* "pcm2", "vtestA" */
  char desc[160];		/* "Realtek ALC897 (Analog)" */
  char name[176];		/* audiod's name: desc, " #n" for the nth alike */
  int unit;			/* pcmN's N, -1 for a userspace device */
  int userspace;		/* listed under "from userspace" */
  int bluetooth;		/* a headset, through bluetoothd */
  int play;
  int record;
} SoundAudiodDevice;

/* A headset bluetoothd plays to (its Audio entry is Active, Role Source). */
typedef struct
{
  char node[32];		/* "dsp.bt0" */
  char name[160];		/* the device's Name */
  char address[24];		/* the device's Address */
  int handsfree;		/* HandsFree: it can record */
} SoundAudiodHeadset;

/*
 * The devices in the text of /dev/sndstat, at most max, in its order.
 * Left out, as audiod leaves them out: its own mixer ("dsp"), devices that
 * neither play nor record, and headset mixers ("dsp.btN") that are not
 * among the headsets given. A headset is named after itself, plays, and
 * records only when hands-free is up.
 */
int SoundAudiodParseSndstat(const char *text,
                            const SoundAudiodHeadset *headsets, int nheadsets,
                            SoundAudiodDevice *devices, int max);

/* The value of a top-level key in a dictionary scutil printed
   ("  Name : Swiss Peak Speaker"). Returns 1 if found, else 0. */
int SoundAudiodScutilValue(const char *text, const char *key, char *value,
                           size_t size);

/* The index of the output (play) or input with audiod's name, or -1. */
int SoundAudiodIndexOfName(const SoundAudiodDevice *devices, int count,
                           const char *name, int play);

/* virtual_oss's quietest shift, which the pane uses as silence */
#define SoundAudiodSilentShift (-31)

/* 0-100 for a virtual_oss gain shift: 100 is 0 dB and each of the eight
   steps below takes 12.5 off, down to 0 for silence */
int SoundAudiodVolumeForShift(int shift);

/* the nearest shift for a volume; the same volume always gives the same
   shift, since a slider sends one value several times */
int SoundAudiodShiftForVolume(int volume);

#ifdef __cplusplus
}
#endif

#endif
