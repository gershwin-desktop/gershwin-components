/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What publishd decides, without processes or sockets, so the tests and
 * the Sharing pane can use it: which services there are, whether one runs,
 * the name to announce it under and the publisher command for it. */

#ifndef PUBLISHD_CORE_H
#define PUBLISHD_CORE_H

#include <stddef.h>

#define PUBLISHD_PIDFILE "/var/run/publishd.pid"

struct pd_service {
    const char *name;   /* sharing-helper's word: "<name>-status" */
    const char *type;   /* DNS-SD service type */
    int port;
};

enum pd_backend {
    PD_BACKEND_NONE = 0,
    PD_BACKEND_AVAHI,   /* avahi-publish-service */
    PD_BACKEND_DNSSD    /* dns-sd -R of mDNSResponder */
};

/* The services the Sharing pane can turn on, as it announces them. */
const struct pd_service *pd_services(size_t *count);

/* 1 when sharing-helper's "<name>-status" answer says the service runs. */
int pd_status_is_running(const char *output);

/* The computer's name without its domain ("studio" for
 * "studio.example.org"), which is how the pane announces it; "localhost"
 * when there is none. */
void pd_short_hostname(const char *nodename, char *out, size_t size);

/* The publisher's argument vector for a service, NULL-terminated in argv
 * (at least 7 entries); port must hold 16 bytes.  Returns the number of
 * arguments, 0 for PD_BACKEND_NONE. */
int pd_publisher_argv(enum pd_backend backend, const char *name,
                      const struct pd_service *service, char *port,
                      const char **argv);

/* 1 when the pid file names a process that is alive, also one the caller
 * may not signal (the pane runs as the user, publishd as root). */
int pd_pidfile_alive(const char *path);

/* Sends sig to the process the pid file names; 0 when it was sent, -1 when
 * there is no such process or the caller may not signal it. Used so that
 * publishd (root) hears about a change at once, not at its next round. */
int pd_pidfile_signal(const char *path, int sig);

#endif
