/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The controls of NetBSD's mixers, audio(4), in the shape of sndiod's.
 *
 * NetBSD has no sound server: programs open /dev/audio, a link to the default
 * device, which only root may point elsewhere. An HD Audio codec can have
 * several ways out, each HDMI port being one; its outputs.dacsel control says
 * which of them play, so each is listed as a device of its own.
 */

#include "SoundControls.h"

#include <sys/types.h>
#include <sys/audioio.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define DEVICES 16	/* no more than this are looked for */

/* Addresses: a mixer control and its channel, or a device and its way out. */
#define CHANNELS 16
#define CONTROL(index, channel) ((unsigned int)(index) * CHANNELS + (channel))
#define DEVICE 0x10000u
#define WAYS 256
#define WAY(unit, way) (DEVICE + (unsigned int)(unit) * WAYS + (way))
#define ONLY_WAY (WAYS - 1)

typedef struct {
	const char *class;
	const char *name;
} Name;

/* Best first; the ones libsndio looks for, then what hdafg(4) calls them. */
static const Name outputs[] = {
	{ AudioCoutputs, AudioNmaster }, { AudioCinputs, AudioNdac },
	{ AudioCoutputs, AudioNdac }, { AudioCoutputs, AudioNoutput },
	{ NULL, NULL }
};
static const Name inputs[] = {
	{ AudioCrecord, AudioNrecord }, { AudioCrecord, AudioNvolume },
	{ AudioCinputs, AudioNrecord }, { AudioCinputs, AudioNvolume },
	{ AudioCinputs, AudioNinput }, { AudioCrecord, AudioNmicrophone },
	{ AudioCinputs, AudioNmicrophone }, { AudioCinputs, AudioNline },
	{ NULL, NULL }
};

static int
open_unit(const char *kind, int unit, int flags)
{
	char path[32];

	snprintf(path, sizeof(path), "/dev/%s%d", kind, unit);
	return open(path, flags | O_CLOEXEC);
}

/* The device /dev/audioctl leads to, or -1. */
static int
default_unit(void)
{
	struct stat link, device;
	char path[32];

	if (stat("/dev/audioctl", &link) != 0) {
		return -1;
	}
	for (int unit = 0; unit < DEVICES; unit++) {
		snprintf(path, sizeof(path), "/dev/audioctl%d", unit);
		if (stat(path, &device) == 0 && device.st_rdev == link.st_rdev) {
			return unit;
		}
	}
	return -1;
}

/* Finds a control by its class and name; returns whether it is there. */
static int
find_control(int fd, const char *class, const char *name, int type,
    mixer_devinfo_t *info)
{
	mixer_devinfo_t of;

	for (info->index = 0; ioctl(fd, AUDIO_MIXER_DEVINFO, info) == 0; info->index++) {
		if (info->type != type || strcmp(info->label.name, name) != 0) {
			continue;
		}
		of.index = info->mixer_class;
		if (ioctl(fd, AUDIO_MIXER_DEVINFO, &of) == 0 &&
		    strcmp(of.label.name, class) == 0) {
			return 1;
		}
	}
	return 0;
}

static SoundControl *
add(SoundControl *c, int max, int *count, int type, unsigned int addr,
    const char *node, const char *func)
{
	SoundControl *new;

	if (*count >= max) {
		return NULL;
	}
	new = &c[(*count)++];
	memset(new, 0, sizeof(*new));
	new->type = type;
	new->addr = addr;
	new->maxval = 1;
	new->unit = -1;
	strlcpy(new->node, node, sizeof(new->node));
	strlcpy(new->func, func, sizeof(new->func));
	return new;
}

static void
add_volume(int fd, const Name *names, const char *node, SoundControl *c, int max, int *count)
{
	mixer_devinfo_t info;
	mixer_ctrl_t state;
	SoundControl *new;
	char mute[MAX_AUDIO_DEV_LEN];

	while (names->name != NULL &&
	    !find_control(fd, names->class, names->name, AUDIO_MIXER_VALUE, &info)) {
		names++;
	}
	if (names->name == NULL) {
		return;
	}
	state.dev = info.index;
	state.type = AUDIO_MIXER_VALUE;
	state.un.value.num_channels = info.un.v.num_channels;
	if (ioctl(fd, AUDIO_MIXER_READ, &state) == 0) {
		for (int i = 0; i < info.un.v.num_channels && i < CHANNELS; i++) {
			new = add(c, max, count, SoundControlNumber,
			    CONTROL(info.index, i), node, "level");
			if (new != NULL) {
				new->unit = info.un.v.num_channels > 1 ? i : -1;
				new->maxval = AUDIO_MAX_GAIN;
				new->value = state.un.value.level[i];
			}
		}
	}
	snprintf(mute, sizeof(mute), "%s." AudioNmute, names->name);
	if (!find_control(fd, names->class, mute, AUDIO_MIXER_ENUM, &info)) {
		return;
	}
	state.dev = info.index;
	state.type = AUDIO_MIXER_ENUM;
	if (ioctl(fd, AUDIO_MIXER_READ, &state) == 0 &&
	    (new = add(c, max, count, SoundControlSwitch, CONTROL(info.index, 0), node, "mute")) != NULL) {
		new->value = state.un.ord != 0;
	}
}

static void
add_device(int unit, int isDefault, SoundControl *c, int max, int *count)
{
	audio_device_t device;
	mixer_devinfo_t ways;
	mixer_ctrl_t state;
	SoundControl *new;
	int fd = open_unit("mixer", unit, O_RDONLY);

	if (fd < 0) {
		return;
	}
	if (ioctl(fd, AUDIO_GETDEV, &device) != 0) {
		close(fd);
		return;
	}
	if (!find_control(fd, AudioCoutputs, "dacsel", AUDIO_MIXER_SET, &ways)) {
		ways.un.s.num_mem = 0;
	} else {
		state.dev = ways.index;
		state.type = AUDIO_MIXER_SET;
		if (ioctl(fd, AUDIO_MIXER_READ, &state) != 0) {
			ways.un.s.num_mem = 0;
		}
	}
	close(fd);
	for (int i = 0; i < ways.un.s.num_mem || i == 0; i++) {
		const char *way = ways.un.s.num_mem > 0 ? ways.un.s.member[i].label.name : "";
		int several = ways.un.s.num_mem > 1;

		new = add(c, max, count, SoundControlChoice,
		    WAY(unit, several ? i : ONLY_WAY), "server", "device");
		if (new == NULL) {
			return;
		}
		new->value = isDefault && (!several || (state.un.mask & ways.un.s.member[i].mask) != 0);
		/* an analog way out is what a sound device is expected to have */
		snprintf(new->display, sizeof(new->display), "%.*s %.*s%s%s",
		    MAX_AUDIO_DEV_LEN, device.name, MAX_AUDIO_DEV_LEN, device.version,
		    strncmp(way, "DAC", 3) != 0 && way[0] != '\0' ? " " : "",
		    strncmp(way, "DAC", 3) != 0 ? way : "");
		if (several) {
			snprintf(new->choice, sizeof(new->choice), "%d %.*s", unit,
			    MAX_AUDIO_DEV_LEN, way);
		} else {
			snprintf(new->choice, sizeof(new->choice), "%d", unit);
		}
	}
}

int
SoundControlsRead(SoundControl *c, int max)
{
	int count = 0;
	int unit = default_unit();
	int fd = unit >= 0 ? open_unit("mixer", unit, O_RDONLY) : -1;

	if (fd >= 0) {
		add_volume(fd, outputs, "output", c, max, &count);
		add_volume(fd, inputs, "input", c, max, &count);
		close(fd);
	}
	for (int i = 0; i < DEVICES; i++) {
		add_device(i, i == unit, c, max, &count);
	}
	return count > 0 ? count : -1;
}

/* What audiocfg(1) does for "default", but by the device's own number. */
static int
set_default_unit(int unit)
{
	char command[256];

	snprintf(command, sizeof(command),
	    "PATH=$PATH:/usr/pkg/bin; %s/bin/sh -c 'cd /dev && "
	    "for f in audio sound audioctl mixer; do ln -sfh ${f}%d $f || exit 1; done'",
	    geteuid() == 0 ? "" : "sudo -A ", unit);
	return system(command) == 0 ? 0 : -1;
}

static int
use_device(unsigned int addr)
{
	int unit = (addr - DEVICE) / WAYS, way = (addr - DEVICE) % WAYS;
	int ok = 1;

	if (way != ONLY_WAY) {
		int fd = open_unit("mixer", unit, O_RDWR);
		mixer_devinfo_t ways;
		mixer_ctrl_t state;

		ok = fd >= 0 && find_control(fd, AudioCoutputs, "dacsel", AUDIO_MIXER_SET, &ways) &&
		    way < ways.un.s.num_mem;
		if (ok) {
			state.dev = ways.index;
			state.type = AUDIO_MIXER_SET;
			state.un.mask = ways.un.s.member[way].mask;
			ok = ioctl(fd, AUDIO_MIXER_WRITE, &state) == 0;
		}
		if (fd >= 0) {
			close(fd);
		}
	}
	if (ok && unit != default_unit()) {
		ok = set_default_unit(unit) == 0;
	}
	return ok ? 0 : -1;
}

static int
set_control(int fd, unsigned int addr, unsigned int value)
{
	mixer_devinfo_t info;
	mixer_ctrl_t state;

	info.index = addr / CHANNELS;
	if (ioctl(fd, AUDIO_MIXER_DEVINFO, &info) != 0) {
		return -1;
	}
	state.dev = info.index;
	state.type = info.type;
	if (info.type == AUDIO_MIXER_VALUE) {
		/* one write sets all channels: keep the others */
		state.un.value.num_channels = info.un.v.num_channels;
		if (ioctl(fd, AUDIO_MIXER_READ, &state) != 0) {
			return -1;
		}
		state.un.value.level[addr % CHANNELS] = value;
	} else {
		state.un.ord = value;
	}
	return ioctl(fd, AUDIO_MIXER_WRITE, &state) == 0 ? 0 : -1;
}

int
SoundControlsChange(SoundControlsDecide decide, void *arg)
{
	SoundControl c[SOUND_CONTROLS_MAX];
	unsigned int addr[SOUND_CONTROLS_MAX], value[SOUND_CONTROLS_MAX];
	int count = SoundControlsRead(c, SOUND_CONTROLS_MAX);
	int changes = count > 0 ? decide(c, count, arg, addr, value) : 0;
	int fd, ok = changes > 0;

	if (ok && addr[0] >= DEVICE) {
		return use_device(addr[0]);
	}
	fd = open_unit("mixer", default_unit(), O_RDWR);
	for (int i = 0; i < changes && ok; i++) {
		ok = set_control(fd, addr[i], value[i]) == 0;
	}
	if (fd >= 0) {
		close(fd);
	}
	return ok ? 0 : -1;
}

/* Not needed: audio(4) gives the hardware's own name. */
char *
SoundKernelMessages(void)
{
	return NULL;
}
