/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/*
 * gershwin-display-status: prints powerd's display state, "1" (on) or "0"
 * (off), once at start and again on every change, one per line, and exits
 * when its standard input reaches end of file, that is when the process that
 * started it is gone.
 *
 * This is a process of its own because NextBSD's libnotify brings in the
 * system libdispatch, which must not be loaded into a GNUstep process next
 * to the libdispatch GNUstep is built with.  EnergyDisplaySleepFollower
 * reads its output.
 */

#include <errno.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

/* NextBSD's <notify.h> includes <os/base.h>, which its SDK does not ship. */
extern uint32_t notify_register_check(const char *name, int *out_token);
extern uint32_t notify_check(int token, int *check);
extern uint32_t notify_get_state(int token, uint64_t *state);

#define STATUS_OK 0
#define DISPLAY_STATUS "com.apple.iokit.hid.displayStatus"
/* notify_check reads shared memory, so asking once a second costs nothing
   and turns the display off at most a second late. */
#define CHECK_INTERVAL_MS 1000

int
main(void)
{
	int token;
	int changed;
	uint64_t state;
	struct pollfd input;
	char buf[64];
	ssize_t n;

	if (notify_register_check(DISPLAY_STATUS, &token) != STATUS_OK) {
		fprintf(stderr, "gershwin-display-status: cannot register for %s\n",
		    DISPLAY_STATUS);
		return 1;
	}
	for (;;) {
		/* The first check after registering always reports a change, so
		   the state is printed once at start. */
		if (notify_check(token, &changed) != STATUS_OK) {
			fprintf(stderr, "gershwin-display-status: cannot check %s\n",
			    DISPLAY_STATUS);
			return 1;
		}
		if (changed) {
			if (notify_get_state(token, &state) != STATUS_OK) {
				fprintf(stderr, "gershwin-display-status: cannot read %s\n",
				    DISPLAY_STATUS);
				return 1;
			}
			if (printf("%d\n", state == 0 ? 0 : 1) < 0 || fflush(stdout) != 0) {
				return 0;
			}
		}
		input.fd = STDIN_FILENO;
		input.events = POLLIN;
		input.revents = 0;
		if (poll(&input, 1, CHECK_INTERVAL_MS) > 0) {
			n = read(STDIN_FILENO, buf, sizeof(buf));
			if (n == 0 || (n < 0 && errno != EINTR)) {
				return 0;
			}
		}
	}
}
