/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The sound controls of OpenBSD and NetBSD as one table, in plain C.
 *
 * On OpenBSD they are those of the sound server sndiod(8): the volume and
 * mute of the device in use as output.level, output.mute, input.level and
 * input.mute, one of each per channel where the hardware has them
 * ("output[0].level"), and one server.device switch for every sound device.
 * On NetBSD they come from the kernel's mixers and are put into the same
 * shape. What they mean is worked out here on the table alone, so it is
 * tested on every system; SoundControlsRead and SoundControlsChange are in
 * SoundControlsOpenBSD.c and SoundControlsNetBSD.c.
 */
#ifndef SOUND_CONTROLS_H
#define SOUND_CONTROLS_H

#ifdef __cplusplus
extern "C" {
#endif

#define SOUND_CONTROLS_NAMEMAX 48
#define SOUND_CONTROLS_MAX 128

enum {
	SoundControlNumber = 1,	/* 0 to maxval */
	SoundControlSwitch,	/* 0 or 1 */
	SoundControlChoice	/* one of several, chosen when 1 */
};

typedef struct {
	unsigned int addr;	/* what the system knows it by */
	int type;
	unsigned int maxval;
	unsigned int value;
	int unit;		/* the channel, or -1 */
	char group[SOUND_CONTROLS_NAMEMAX];	/* "" for the device in use */
	char node[SOUND_CONTROLS_NAMEMAX];		/* "output", "server" */
	char func[SOUND_CONTROLS_NAMEMAX];		/* "level", "device" */
	char choice[SOUND_CONTROLS_NAMEMAX];	/* a choice's own name, "0"; starts with the device's number */
	char display[SOUND_CONTROLS_NAMEMAX];	/* what the hardware is called */
} SoundControl;

typedef struct {
	char choice[SOUND_CONTROLS_NAMEMAX];	/* the switch that selects it */
	int inUse;
	char name[SOUND_CONTROLS_NAMEMAX];
} SoundControlsDevice;

/*
 * The levels of the left and right channel of node ("output" or "input"),
 * 0.0 to 1.0. Returns 2 when the channels have levels of their own, 1 when
 * one level serves both (then left and right are the same) and 0 when the
 * device has no volume.
 */
int SoundControlsLevels(const SoundControl *c, int count, const char *node,
    float *left, float *right);

/* Whether node is muted, or -1 when the device has no mute switch. */
int SoundControlsMuted(const SoundControl *c, int count, const char *node);

/*
 * The changes that set node's levels, or its mute switch, as addresses and
 * values. Both arrays need room for SOUND_CONTROLS_MAX.
 * Return how many there are.
 */
int SoundControlsSetLevels(const SoundControl *c, int count, const char *node,
    float left, float right, unsigned int *addr, unsigned int *value);
int SoundControlsSetMuted(const SoundControl *c, int count, const char *node,
    int muted, unsigned int *addr, unsigned int *value);

/*
 * The sound devices that are there. sndiod has a server.device switch for
 * every device it may use, and leaves the name of the missing ones empty;
 * the one in use is listed even without a name.
 */
int SoundControlsDevices(const SoundControl *c, int count,
    SoundControlsDevice *devices, int max);

/* The change that makes the system use the device, like the ones above. */
int SoundControlsSetDevice(const SoundControl *c, int count, const char *choice,
    unsigned int *addr, unsigned int *value);

/*
 * What the hardware behind a driver's device ("azalia0", the name sndiod
 * gives) is called in the kernel's messages: the codec in use or the USB
 * device's own name. The last message counts, since the messages of earlier
 * starts may still be there. Returns 0 when they do not say.
 */
int SoundHardwareName(const char *messages, const char *device,
    char *name, unsigned long size);

/* The rest talks to the system: OpenBSD and NetBSD only. */

/* The kernel's messages, to be freed by the caller, or NULL. */
char *SoundKernelMessages(void);

/*
 * Reads all controls; returns how many, or -1 when there is no sound.
 * Nothing is kept open: sndiod holds a device open as long as somebody is
 * connected and only looks for new devices when it opens them.
 */
int SoundControlsRead(SoundControl *c, int max);

/*
 * Reads the controls, asks decide what to change and sets that, all on one
 * connection: the addresses are only good for as long as it lasts. Returns
 * 0, or -1 when that fails or decide finds nothing to set.
 */
typedef int (*SoundControlsDecide)(const SoundControl *c, int count, void *arg,
    unsigned int *addr, unsigned int *value);
int SoundControlsChange(SoundControlsDecide decide, void *arg);

#ifdef __cplusplus
}
#endif

#endif
