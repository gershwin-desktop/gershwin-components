/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * publishd - announces the services the Sharing pane turned on.
 *
 * The init system starts it at boot, before any login, so a computer is
 * found on the network whether or not anyone opened the Sharing pane or
 * logged in at all, and with any login screen.  Every few seconds it asks
 * sharing-helper which services run and keeps one mDNS publisher
 * (avahi-publish-service or mDNSResponder's dns-sd) per running service: it
 * starts one when a service is turned on, stops it when the service is
 * turned off, starts it again when it died and announces under the new
 * name when the computer is renamed.  The Sharing pane announces nothing
 * itself while publishd runs.
 *
 *   publishd [-f] [-i seconds] [-h sharing-helper] [-p pidfile]
 *
 *   -f  stay in the foreground (systemd); otherwise it detaches
 *
 * SIGHUP asks for a round at once, SIGTERM stops every announcement.
 *
 * On NextBSD mDNSResponder keeps the service files sharing-helper writes,
 * so there publishd has nothing to do and exits.
 */

#include "publishd-core.h"
#include "nextbsd.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <syslog.h>
#include <time.h>
#include <unistd.h>

#define MAX_SERVICES 16

/* A publisher that ends within this many seconds of its start (no mDNS
 * daemon running, say) is started again only after RETRY_DELAY. */
#define QUICK_EXIT 5
#define RETRY_DELAY 60

struct publisher {
    pid_t pid;
    time_t started;
    time_t not_before;
};

static volatile sig_atomic_t stop_requested = 0;
static struct publisher publishers[MAX_SERVICES];
static char announced_name[256] = "";
static const char *pidfile = PUBLISHD_PIDFILE;

static void on_signal(int sig)
{
    (void)sig;
    stop_requested = 1;
}

/* SIGHUP only ends the wait, for a round right away. */
static void on_hangup(int sig)
{
    (void)sig;
}

static int on_path(const char *tool)
{
    const char *path = getenv("PATH");
    char dir[512];
    char candidate[1024];
    const char *p;
    size_t len;

    for (p = path ? path : ""; *p != '\0'; p += len + (p[len] == ':')) {
        len = strcspn(p, ":");
        if (len == 0 || len >= sizeof(dir)) {
            continue;
        }
        memcpy(dir, p, len);
        dir[len] = '\0';
        snprintf(candidate, sizeof(candidate), "%s/%s", dir, tool);
        if (access(candidate, X_OK) == 0) {
            return 1;
        }
    }
    return 0;
}

/* Checked on every round: the mDNS software may be installed after boot. */
static enum pd_backend current_backend(void)
{
    if (on_path("avahi-publish-service")) {
        return PD_BACKEND_AVAHI;
    }
    if (on_path("dns-sd")) {
        return PD_BACKEND_DNSSD;
    }
    return PD_BACKEND_NONE;
}

/* Runs "sharing-helper <name>-status" and says whether the answer is
 * "running". */
static int service_running(const char *helper, const char *name)
{
    char command[64];
    char output[128];
    int fds[2];
    pid_t pid;
    ssize_t n;
    size_t used = 0;
    int status;

    snprintf(command, sizeof(command), "%s-status", name);
    if (pipe(fds) != 0) {
        return 0;
    }
    pid = fork();
    if (pid < 0) {
        close(fds[0]);
        close(fds[1]);
        return 0;
    }
    if (pid == 0) {
        int devnull = open("/dev/null", O_RDWR);
        dup2(fds[1], STDOUT_FILENO);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDERR_FILENO);
        }
        close(fds[0]);
        execl(helper, helper, command, (char *)NULL);
        _exit(127);
    }
    close(fds[1]);
    while (used + 1 < sizeof(output)
           && (n = read(fds[0], output + used, sizeof(output) - 1 - used)) > 0) {
        used += (size_t)n;
    }
    output[used] = '\0';
    close(fds[0]);
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
    return pd_status_is_running(output);
}

static void start_publisher(size_t i, const struct pd_service *service,
                            enum pd_backend backend, const char *name, time_t now)
{
    const char *argv[8];
    char port[16];
    pid_t pid;

    if (pd_publisher_argv(backend, name, service, port, argv) == 0) {
        return;
    }
    pid = fork();
    if (pid < 0) {
        return;
    }
    if (pid == 0) {
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
        }
        execvp(argv[0], (char *const *)argv);
        _exit(127);
    }
    publishers[i].pid = pid;
    publishers[i].started = now;
    syslog(LOG_INFO, "announcing %s as %s", service->type, name);
}

static void stop_publisher(size_t i)
{
    int status;

    if (publishers[i].pid <= 0) {
        return;
    }
    kill(publishers[i].pid, SIGTERM);
    while (waitpid(publishers[i].pid, &status, 0) < 0 && errno == EINTR) {
    }
    publishers[i].pid = 0;
}

static void stop_all(size_t count)
{
    size_t i;

    for (i = 0; i < count; i++) {
        stop_publisher(i);
    }
}

/* Notes publishers that ended by themselves, to be started again. */
static void reap(size_t count, time_t now)
{
    pid_t pid;
    int status;
    size_t i;

    while ((pid = waitpid(-1, &status, WNOHANG)) > 0) {
        for (i = 0; i < count; i++) {
            if (publishers[i].pid == pid) {
                publishers[i].pid = 0;
                if (now - publishers[i].started < QUICK_EXIT) {
                    publishers[i].not_before = now + RETRY_DELAY;
                }
            }
        }
    }
}

/* Runs "sharing-helper get-hostname": on NextBSD the computer name is not
 * the kernel hostname. */
static int helper_computer_name(const char *helper, char *name, size_t size)
{
    char command[512];
    FILE *p;

    snprintf(command, sizeof(command), "%s get-hostname", helper);
    p = popen(command, "r");
    if (p == NULL) {
        return -1;
    }
    if (fgets(name, (int)size, p) == NULL) {
        name[0] = '\0';
    }
    if (pclose(p) != 0) {
        return -1;
    }
    name[strcspn(name, "\n")] = '\0';
    return name[0] == '\0' ? -1 : 0;
}

/* mDNSResponder announces service files, so on NextBSD a round keeps those
 * in step with what runs instead of running publishers. */
static void nextbsd_round(const char *helper)
{
    size_t count;
    const struct pd_service *services = pd_services(&count);
    char name[256];

    if (helper_computer_name(helper, name, sizeof(name)) != 0) {
        syslog(LOG_ERR, "cannot get the computer name");
        return;
    }
    for (size_t i = 0; i < count; i++) {
        const char *service = services[i].name;
        int publish;
        switch (nextbsd_publication(service)) {
        case PUBLICATION_BY_SSHD:
            continue;
        case PUBLICATION_RENAME_ONLY:
            if (!nextbsd_is_published(NEXTBSD_SERVICES_DIR, service)) {
                continue;
            }
            publish = 1;
            break;
        case PUBLICATION_FOLLOWS_SERVICE:
        default:
            publish = service_running(helper, service);
            break;
        }
        if (publish) {
            nextbsd_publish(NEXTBSD_SERVICES_DIR, service, name,
                            services[i].type, services[i].port);
        } else {
            nextbsd_unpublish(NEXTBSD_SERVICES_DIR, service);
        }
    }
}

static void one_round(const char *helper)
{
    size_t count;
    const struct pd_service *services = pd_services(&count);
    enum pd_backend backend = current_backend();
    struct utsname un;
    char name[256];
    time_t now = time(NULL);
    size_t i;

    if (count > MAX_SERVICES) {
        count = MAX_SERVICES;
    }
    reap(count, now);
    pd_short_hostname(uname(&un) == 0 ? un.nodename : NULL, name, sizeof(name));
    if (strcmp(name, announced_name) != 0) {
        /* Renamed: every announcement goes out again under the new name. */
        stop_all(count);
        snprintf(announced_name, sizeof(announced_name), "%s", name);
    }
    for (i = 0; i < count; i++) {
        int running = service_running(helper, services[i].name);
        if (running && publishers[i].pid == 0 && backend != PD_BACKEND_NONE
            && now >= publishers[i].not_before) {
            start_publisher(i, &services[i], backend, name, now);
        } else if (!running && publishers[i].pid > 0) {
            syslog(LOG_INFO, "no longer announcing %s", services[i].type);
            stop_publisher(i);
        }
    }
}

static int write_pidfile(void)
{
    FILE *f = fopen(pidfile, "w");

    if (f == NULL) {
        return -1;
    }
    fprintf(f, "%ld\n", (long)getpid());
    fclose(f);
    chmod(pidfile, 0644);
    return 0;
}

static void usage(void)
{
    fprintf(stderr, "usage: publishd [-f] [-i seconds] [-h sharing-helper] [-p pidfile]\n");
    exit(2);
}

int main(int argc, char **argv)
{
    const char *helper = "/System/Library/Tools/sharing-helper";
    int foreground = 0;
    int interval = 10;
    struct utsname un;
    struct sigaction sa;
    int opt;
    size_t count;

    while ((opt = getopt(argc, argv, "fi:h:p:")) != -1) {
        switch (opt) {
        case 'f':
            foreground = 1;
            break;
        case 'i':
            interval = atoi(optarg);
            if (interval < 1) {
                usage();
            }
            break;
        case 'h':
            helper = optarg;
            break;
        case 'p':
            pidfile = optarg;
            break;
        default:
            usage();
        }
    }

    int nextbsd = uname(&un) == 0 && nextbsd_is_sysname(un.sysname);

    /* Started by init, PATH may hold only /bin and /sbin, while the mDNS
     * tools live in /usr/local on the BSDs. */
    {
        const char *standard = "/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin";
        const char *inherited = getenv("PATH");
        char path[2048];
        snprintf(path, sizeof(path), "%s%s%s", inherited ? inherited : "",
                 inherited && *inherited ? ":" : "", standard);
        setenv("PATH", path, 1);
    }

    if (!foreground && daemon(0, 0) != 0) {
        perror("publishd: daemon");
        return 1;
    }
    openlog("publishd", LOG_PID, LOG_DAEMON);
    if (write_pidfile() != 0) {
        syslog(LOG_WARNING, "cannot write %s; the Sharing pane will announce on its own too",
               pidfile);
    }

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_signal;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sa.sa_handler = on_hangup;
    sigaction(SIGHUP, &sa, NULL);

    while (!stop_requested) {
        if (nextbsd) {
            nextbsd_round(helper);
        } else {
            one_round(helper);
        }
        /* sleep returns early when a signal arrives. */
        sleep((unsigned)interval);
    }

    pd_services(&count);
    stop_all(count > MAX_SERVICES ? MAX_SERVICES : count);
    unlink(pidfile);
    syslog(LOG_INFO, "stopped");
    closelog();
    return 0;
}
