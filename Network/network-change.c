/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * gershwin-network-change: prints a line each time configd or ipconfigd
 * post com.apple.system.config.network_change, and once at start, and
 * exits when its standard input reaches end of file, that is when the
 * process that started it is gone.
 *
 * This is a process of its own because NextBSD's libnotify brings in the
 * system libdispatch, which must not be loaded into a GNUstep process next
 * to the libdispatch GNUstep is built with.  NextBSDNetworkBackend reads
 * its output.
 */

#include <errno.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

/* NextBSD's <notify.h> includes <os/base.h>, which its SDK does not ship. */
extern uint32_t notify_register_check(const char *name, int *out_token);
extern uint32_t notify_check(int token, int *check);

#define STATUS_OK 0
#define NETWORK_CHANGE "com.apple.system.config.network_change"
/* notify_check reads shared memory, so asking once a second costs nothing;
   notify_register_file_descriptor is not supported on NextBSD. */
#define CHECK_INTERVAL_MS 1000

int
main(void)
{
	int token;
	int changed;
	struct pollfd input;
	char buf[64];
	ssize_t n;

	if (notify_register_check(NETWORK_CHANGE, &token) != STATUS_OK) {
		fprintf(stderr, "gershwin-network-change: cannot register for %s\n",
		    NETWORK_CHANGE);
		return 1;
	}
	for (;;) {
		/* The first check after registering always reports a change. */
		if (notify_check(token, &changed) != STATUS_OK) {
			fprintf(stderr, "gershwin-network-change: cannot check %s\n",
			    NETWORK_CHANGE);
			return 1;
		}
		if (changed) {
			if (printf("changed\n") < 0 || fflush(stdout) != 0) {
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
