/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The controls of sndiod(8), through libsndio. */

#include "SoundControls.h"

#include <sys/types.h>
#include <sys/msgbuf.h>
#include <sys/sysctl.h>
#include <sndio.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

char *
SoundKernelMessages(void)
{
	int mib[2] = { CTL_KERN, KERN_MSGBUFSIZE };
	int size;
	size_t length = sizeof(size);
	struct msgbuf *buffer;
	char *messages = NULL;

	if (sysctl(mib, 2, &size, &length, NULL, 0) != 0 || size <= 0) {
		return NULL;
	}
	length = offsetof(struct msgbuf, msg_bufc) + size;
	buffer = calloc(1, length);
	mib[1] = KERN_MSGBUF;
	if (buffer != NULL && sysctl(mib, 2, buffer, &length, NULL, 0) == 0 &&
	    buffer->msg_bufs > 0 && buffer->msg_bufs <= size) {
		messages = malloc(buffer->msg_bufs + 1);
	}
	if (messages != NULL) {
		char *end = messages;

		/* the buffer is a ring; its oldest byte is where it writes next */
		for (long i = 0; i < buffer->msg_bufs; i++) {
			char c = buffer->msg_bufc[(buffer->msg_bufx + i) % buffer->msg_bufs];

			if (c != '\0') {
				*end++ = c;
			}
		}
		*end = '\0';
	}
	free(buffer);
	return messages;
}

typedef struct {
	SoundControl *c;
	int max;
	int count;
} Table;

/* Called once for every control, and with NULL after the last one. */
static void
add_control(void *arg, struct sioctl_desc *d, int value)
{
	Table *t = arg;
	SoundControl *c;
	int type;

	if (d == NULL || t->count >= t->max) {
		return;
	}
	switch (d->type) {
	case SIOCTL_NUM:
		type = SoundControlNumber;
		break;
	case SIOCTL_SW:
		type = SoundControlSwitch;
		break;
	case SIOCTL_SEL:
		type = SoundControlChoice;
		break;
	default:
		return;
	}
	c = &t->c[t->count++];
	memset(c, 0, sizeof(*c));
	c->addr = d->addr;
	c->type = type;
	c->maxval = d->maxval;
	c->value = value;
	c->unit = d->node0.unit;
	strlcpy(c->group, d->group, sizeof(c->group));
	strlcpy(c->node, d->node0.name, sizeof(c->node));
	strlcpy(c->func, d->func, sizeof(c->func));
	strlcpy(c->choice, d->node1.name, sizeof(c->choice));
	strlcpy(c->display, d->display, sizeof(c->display));
}

int
SoundControlsRead(SoundControl *c, int max)
{
	Table t = { c, max, 0 };
	struct sioctl_hdl *hdl = sioctl_open(SIO_DEVANY, SIOCTL_READ, 0);
	int ok;

	if (hdl == NULL) {
		return -1;
	}
	ok = sioctl_ondesc(hdl, add_control, &t);
	sioctl_close(hdl);
	return ok ? t.count : -1;
}

int
SoundControlsChange(SoundControlsDecide decide, void *arg)
{
	SoundControl c[SOUND_CONTROLS_MAX];
	unsigned int addr[SOUND_CONTROLS_MAX], value[SOUND_CONTROLS_MAX];
	Table t = { c, SOUND_CONTROLS_MAX, 0 };
	struct sioctl_hdl *hdl = sioctl_open(SIO_DEVANY, SIOCTL_READ | SIOCTL_WRITE, 0);
	int changes = 0, ok;

	if (hdl == NULL) {
		return -1;
	}
	ok = sioctl_ondesc(hdl, add_control, &t);
	if (ok) {
		changes = decide(c, t.count, arg, addr, value);
	}
	for (int i = 0; i < changes && ok; i++) {
		ok = sioctl_setval(hdl, addr[i], value[i]);
	}
	sioctl_close(hdl);
	return ok && changes > 0 ? 0 : -1;
}
