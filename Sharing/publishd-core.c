/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "publishd-core.h"

#include <ctype.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>

/* The types and ports GSServiceDiscoveryManager announces. */
static const struct pd_service services[] = {
    { "ssh", "_ssh._tcp", 22 },
    { "sftp", "_sftp-ssh._tcp", 22 },
    { "vnc", "_rfb._tcp", 5900 },
    { "afp", "_afpovertcp._tcp", 548 },
    { "smb", "_smb._tcp", 445 },
    { "web", "_http._tcp", 80 },
    { "media", "_dlna._tcp", 8200 },
    { "rdp", "_rdp._tcp", 3389 },
};

const struct pd_service *pd_services(size_t *count)
{
    *count = sizeof(services) / sizeof(services[0]);
    return services;
}

int pd_status_is_running(const char *output)
{
    size_t len;

    if (output == NULL) {
        return 0;
    }
    while (*output == ' ' || *output == '\t') {
        output++;
    }
    len = strlen("running");
    if (strncmp(output, "running", len) != 0) {
        return 0;
    }
    /* "running" alone on its line, not "running-something". */
    return output[len] == '\0' || output[len] == '\n' || output[len] == '\r'
        || output[len] == ' ';
}

void pd_short_hostname(const char *nodename, char *out, size_t size)
{
    size_t i = 0;

    if (size == 0) {
        return;
    }
    if (nodename != NULL) {
        while (nodename[i] != '\0' && nodename[i] != '.' && i + 1 < size) {
            out[i] = nodename[i];
            i++;
        }
    }
    out[i] = '\0';
    if (i == 0) {
        snprintf(out, size, "%s", "localhost");
    }
}

int pd_publisher_argv(enum pd_backend backend, const char *name,
                      const struct pd_service *service, char *port,
                      const char **argv)
{
    int n = 0;

    snprintf(port, 16, "%d", service->port);
    switch (backend) {
    case PD_BACKEND_AVAHI:
        argv[n++] = "avahi-publish-service";
        argv[n++] = name;
        argv[n++] = service->type;
        argv[n++] = port;
        break;
    case PD_BACKEND_DNSSD:
        argv[n++] = "dns-sd";
        argv[n++] = "-R";
        argv[n++] = name;
        argv[n++] = service->type;
        argv[n++] = "local.";
        argv[n++] = port;
        break;
    default:
        break;
    }
    argv[n] = NULL;
    return n;
}

/* 1 and the pid in *pid when the pid file holds a plausible process id. */
static int pd_read_pidfile(const char *path, pid_t *pid)
{
    FILE *f = fopen(path, "r");
    char line[32];
    char *end;
    long value;

    if (f == NULL) {
        return 0;
    }
    if (fgets(line, sizeof(line), f) == NULL) {
        fclose(f);
        return 0;
    }
    fclose(f);
    errno = 0;
    value = strtol(line, &end, 10);
    if (errno != 0 || end == line || value <= 1 || (*end != '\0' && !isspace((unsigned char)*end))) {
        return 0;
    }
    *pid = (pid_t)value;
    return 1;
}

int pd_pidfile_alive(const char *path)
{
    pid_t pid;

    if (!pd_read_pidfile(path, &pid)) {
        return 0;
    }
    if (kill(pid, 0) == 0) {
        return 1;
    }
    return errno == EPERM;
}

int pd_pidfile_signal(const char *path, int sig)
{
    pid_t pid;

    if (!pd_read_pidfile(path, &pid)) {
        return -1;
    }
    return kill(pid, sig) == 0 ? 0 : -1;
}
