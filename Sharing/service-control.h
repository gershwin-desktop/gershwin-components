/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The system services the Sharing pane turns on and off (sshd, Netatalk,
 * Samba, xrdp), with whichever init system started the computer: whether
 * one runs, and starting or stopping it for good, so that it is in the
 * same state after a restart. sharing-helper uses it, and through the
 * helper Setup Assistant too. Plain C without GNUstep, like the helper.
 */

#ifndef SERVICE_CONTROL_H
#define SERVICE_CONTROL_H

#include <stddef.h>

typedef enum {
    SERVICE_INIT_SYSTEMD,  /* Arch, Manjaro, Debian, Ubuntu, Zorin */
    SERVICE_INIT_SYSV,     /* Devuan, Debian without systemd */
    SERVICE_INIT_OPENRC,   /* Artix OpenRC, Devuan with OpenRC */
    SERVICE_INIT_RUNIT,    /* Void, Artix runit */
    SERVICE_INIT_S6,       /* Artix s6 */
    SERVICE_INIT_DINIT,    /* Artix dinit */
    SERVICE_INIT_BSDRC,    /* FreeBSD, GhostBSD */
    SERVICE_INIT_RCCTL,    /* OpenBSD */
    SERVICE_INIT_LAUNCHD,  /* NextBSD */
    SERVICE_INIT_NETBSDRC  /* NetBSD: name=YES in rc.conf, service(8) */
} ServiceInit;

/* A service as the systems name it. */
typedef struct {
    /* Its names, NULL terminated: the first one the system has a service
     * of is used, e.g. ssh on Debian and its children, sshd elsewhere. */
    const char *const *names;
    /* The daemon's process name, whose pid file and process tell that it
     * runs to every account, and whatever started it. */
    const char *process;
    /* sshd's pid files and the like, NULL terminated; may be NULL. */
    const char *const *pidfiles;
    /* A systemd socket unit that starts the service on demand, stopped
     * with it; may be NULL. */
    const char *systemd_socket;
    /* NextBSD: the launchd job and the pid file it leaves; may be NULL. */
    const char *launchd_job;
    const char *launchd_pidfile;
} ServiceInfo;

/* Runs a program found in PATH with the arguments (argv[0] is its name).
 * When out is not NULL, what it prints goes there, cut to outlen - 1 bytes
 * and NUL terminated. Returns its exit status, or -1 when it did not run. */
typedef int (*ServiceRunner)(char *const argv[], char *out, size_t outlen, void *ctx);

/* The runner the helper uses: fork and execvp, standard error dropped. */
int service_exec(char *const argv[], char *out, size_t outlen, void *ctx);

/* All paths are taken below root: "" for the running system, a scratch
 * directory in the tests. */

/* The init system of the running system: the one the program was built
 * for on the BSDs, NextBSD by its name, on Linux by what the init system
 * keeps in /run. */
ServiceInit service_detect(const char *root);
/* The Linux part of it. */
ServiceInit service_linux_init(const char *root);

/* The name the system has the service under, or NULL when it has none of
 * them (the service is then not installed). */
const char *service_name(ServiceInit init, const char *root, const ServiceInfo *info);

/* 1 when the service runs, 0 when not, -1 when that cannot be told. */
int service_running(ServiceInit init, const char *root, const ServiceInfo *info,
                    ServiceRunner run, void *ctx);

/* Starts the service and has it start at every boot (enable 1), or stops
 * it and keeps it from starting at boot (enable 0): a service that came
 * back after a restart would be on while the pane said it was off.
 * Returns 0, or -1 when the init system refused. */
int service_set(ServiceInit init, const char *root, const ServiceInfo *info, int enable,
                ServiceRunner run, void *ctx);

/* Has a running service read its configuration again (SIGHUP where the
 * init system has no reload). Returns 0, also when it does not run, or -1. */
int service_reload(ServiceInit init, const char *root, const ServiceInfo *info,
                   ServiceRunner run, void *ctx);

#endif
