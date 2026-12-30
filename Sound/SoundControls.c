/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "SoundControls.h"

#include <string.h>

/* The next control at or after i that is func of node on the device in use. */
static int
next_control(const SoundControl *c, int count, int i, int type,
    const char *node, const char *func)
{
	for (; i < count; i++) {
		if (c[i].type == type && c[i].group[0] == '\0' &&
		    strcmp(c[i].node, node) == 0 && strcmp(c[i].func, func) == 0) {
			return i;
		}
	}
	return -1;
}

/* Channels alternate between left and right: front, then rear and so on. */
static int
is_right(const SoundControl *c)
{
	return c->unit > 0 && c->unit % 2 == 1;
}

int
SoundControlsLevels(const SoundControl *c, int count, const char *node,
    float *left, float *right)
{
	int haveLeft = 0, haveRight = 0;

	for (int i = 0; (i = next_control(c, count, i, SoundControlNumber, node, "level")) >= 0; i++) {
		float level = c[i].maxval > 0 ? (float)c[i].value / (float)c[i].maxval : 0.0f;

		if (is_right(&c[i])) {
			if (!haveRight) {
				*right = level;
				haveRight = 1;
			}
		} else if (!haveLeft) {
			*left = level;
			haveLeft = 1;
		}
	}
	if (haveLeft && !haveRight) {
		*right = *left;
	} else if (haveRight && !haveLeft) {
		*left = *right;
	}
	return haveLeft + haveRight;
}

int
SoundControlsMuted(const SoundControl *c, int count, const char *node)
{
	int muted = -1;

	/* silent only when every channel is */
	for (int i = 0; (i = next_control(c, count, i, SoundControlSwitch, node, "mute")) >= 0; i++) {
		if (c[i].value == 0) {
			return 0;
		}
		muted = 1;
	}
	return muted;
}

int
SoundControlsSetLevels(const SoundControl *c, int count, const char *node,
    float left, float right, unsigned int *addr, unsigned int *value)
{
	int changes = 0;

	for (int i = 0; (i = next_control(c, count, i, SoundControlNumber, node, "level")) >= 0; i++) {
		float level = is_right(&c[i]) ? right
			    : c[i].unit < 0 && right > left ? right : left;

		if (!(level > 0.0f)) {	/* also NaN */
			level = 0.0f;
		} else if (level > 1.0f) {
			level = 1.0f;
		}
		addr[changes] = c[i].addr;
		value[changes++] = (unsigned int)(level * (float)c[i].maxval + 0.5f);
	}
	return changes;
}

int
SoundControlsSetMuted(const SoundControl *c, int count, const char *node,
    int muted, unsigned int *addr, unsigned int *value)
{
	int changes = 0;

	for (int i = 0; (i = next_control(c, count, i, SoundControlSwitch, node, "mute")) >= 0; i++) {
		addr[changes] = c[i].addr;
		value[changes++] = muted ? 1 : 0;
	}
	return changes;
}

int
SoundControlsDevices(const SoundControl *c, int count,
    SoundControlsDevice *devices, int max)
{
	int found = 0;

	for (int i = 0; found < max &&
	    (i = next_control(c, count, i, SoundControlChoice, "server", "device")) >= 0; i++) {
		if (c[i].display[0] == '\0' && c[i].value == 0) {
			continue;
		}
		memcpy(devices[found].choice, c[i].choice, sizeof(devices[found].choice));
		devices[found].inUse = c[i].value != 0;
		memcpy(devices[found].name, c[i].display, sizeof(devices[found].name));
		found++;
	}
	return found;
}

int
SoundControlsSetDevice(const SoundControl *c, int count, const char *choice,
    unsigned int *addr, unsigned int *value)
{
	for (int i = 0; (i = next_control(c, count, i, SoundControlChoice, "server", "device")) >= 0; i++) {
		if (strcmp(c[i].choice, choice) == 0) {
			*addr = c[i].addr;
			*value = 1;
			return 1;
		}
	}
	return 0;
}

/* Copies what lies between from and to, both within one line. */
static int
copy_between(const char *from, const char *to, char *name, unsigned long size)
{
	unsigned long length = to - from;

	if (length == 0 || size == 0) {
		return 0;
	}
	if (length >= size) {
		length = size - 1;
	}
	memcpy(name, from, length);
	name[length] = '\0';
	return 1;
}

/* The first text in a line that ends at end. */
static const char *
find_in_line(const char *line, const char *end, const char *text)
{
	const char *found = strstr(line, text);

	return found != NULL && found < end ? found + strlen(text) : NULL;
}

int
SoundHardwareName(const char *messages, const char *device,
    char *name, unsigned long size)
{
	size_t length = strlen(device);
	int found = 0;

	if (length == 0) {
		return 0;
	}
	for (const char *line = messages, *end; *line != '\0'; line = *end ? end + 1 : end) {
		const char *from, *to;

		end = line + strcspn(line, "\n");
		if (strncmp(line, device, length) != 0) {
			continue;
		}
		/* azalia0: codecs: Realtek ALC225, Intel/0x2812, using Realtek ALC225 */
		if (line[length] == ':' &&
		    (from = find_in_line(line, end, ": codecs: ")) != NULL) {
			const char *used = find_in_line(from, end, ", using ");

			found |= copy_between(used != NULL ? used : from, end, name, size);
		/* uaudio0 at uhub0 port 5 configuration 1 interface 1 "Maker Headset" rev ... */
		} else if (strncmp(device, "uaudio", 6) == 0 && line[length] == ' ' &&
		    (from = find_in_line(line, end, "\"")) != NULL &&
		    (to = find_in_line(from, end, "\"")) != NULL) {
			found |= copy_between(from, to - 1, name, size);
		}
	}
	return found;
}
