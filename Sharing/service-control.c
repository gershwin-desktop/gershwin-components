/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "service-control.h"
#include "nextbsd.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>

int service_exec(char *const argv[], char *out, size_t outlen, void *ctx)
{
    (void)ctx;
    int pipefd[2] = { -1, -1 };
    if (out != NULL && pipe(pipefd) != 0) {
        return -1;
    }
    pid_t pid = fork();
    if (pid < 0) {
        if (out != NULL) {
            close(pipefd[0]);
            close(pipefd[1]);
        }
        return -1;
    }
    if (pid == 0) {
        int null = open("/dev/null", O_RDWR);
        if (null >= 0) {
            dup2(null, STDIN_FILENO);
            dup2(null, STDERR_FILENO);
            dup2(out != NULL ? pipefd[1] : null, STDOUT_FILENO);
        }
        execvp(argv[0], argv);
        _exit(127);
    }
    if (out != NULL) {
        close(pipefd[1]);
        size_t used = 0;
        for (;;) {
            char buffer[512];
            ssize_t got = read(pipefd[0], buffer, sizeof(buffer));
            if (got < 0 && errno == EINTR) {
                continue;
            }
            if (got <= 0) {
                break;
            }
            /* Read to the end, so the program never waits on a full pipe. */
            size_t keep = (size_t)got;
            if (outlen > 0 && keep > outlen - 1 - used) {
                keep = outlen - 1 - used;
            }
            memcpy(out + used, buffer, keep);
            used += keep;
        }
        if (outlen > 0) {
            out[used] = '\0';
        }
        close(pipefd[0]);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) {
            return -1;
        }
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) == 127) {
        return -1;
    }
    return WEXITSTATUS(status);
}

static void at(char *buf, size_t size, const char *root, const char *path)
{
    snprintf(buf, size, "%s%s", root, path);
}

static int exists(const char *root, const char *path)
{
    char full[1024];
    at(full, sizeof(full), root, path);
    return access(full, F_OK) == 0;
}

static int exists_in(const char *root, const char *const dirs[], size_t count, const char *name,
                     const char *suffix)
{
    for (size_t i = 0; i < count; i++) {
        char path[512];
        snprintf(path, sizeof(path), "%s/%s%s", dirs[i], name, suffix);
        if (exists(root, path)) {
            return 1;
        }
    }
    return 0;
}

#define COUNT(array) (sizeof(array) / sizeof((array)[0]))

static const char *const systemd_dirs[] = { "/etc/systemd/system", "/usr/lib/systemd/system", "/lib/systemd/system" };
static const char *const initd_dirs[] = { "/etc/init.d" };
static const char *const runit_dirs[] = { "/etc/sv", "/etc/runit/sv" };
static const char *const s6_dirs[] = { "/etc/s6/sv" };
static const char *const dinit_dirs[] = { "/etc/dinit.d" };
static const char *const bsdrc_dirs[] = { "/etc/rc.d", "/usr/local/etc/rc.d" };
/* pkgsrc leaves the scripts of its packages in /usr/pkg/share/examples/rc.d
 * and copies them to /etc/rc.d, the only place rc reads. */
static const char *const netbsd_dirs[] = { "/etc/rc.d" };

ServiceInit service_linux_init(const char *root)
{
    /* What each init system keeps in /run while it runs the computer;
     * systemd's is the mark sd_booted checks. A system can have the tools
     * of several installed, only one of them started it. */
    if (exists(root, "/run/systemd/system")) {
        return SERVICE_INIT_SYSTEMD;
    }
    if (exists(root, "/run/s6-rc")) {
        return SERVICE_INIT_S6;
    }
    if (exists(root, "/run/dinitctl")) {
        return SERVICE_INIT_DINIT;
    }
    if (exists(root, "/run/runit")) {
        return SERVICE_INIT_RUNIT;
    }
    if (exists(root, "/run/openrc")) {
        return SERVICE_INIT_OPENRC;
    }
    return SERVICE_INIT_SYSV;
}

ServiceInit service_detect(const char *root)
{
#if defined(__linux__)
    return service_linux_init(root);
#elif defined(__OpenBSD__)
    (void)root;
    return SERVICE_INIT_RCCTL;
#elif defined(__NetBSD__)
    (void)root;
    return SERVICE_INIT_NETBSDRC;
#else
    /* NextBSD's compiler also says FreeBSD; only the running system can
     * tell the two apart. */
    (void)root;
    struct utsname name;
    if (uname(&name) == 0 && nextbsd_is_sysname(name.sysname)) {
        return SERVICE_INIT_LAUNCHD;
    }
    return SERVICE_INIT_BSDRC;
#endif
}

const char *service_name(ServiceInit init, const char *root, const ServiceInfo *info)
{
    for (size_t i = 0; info->names[i] != NULL; i++) {
        const char *name = info->names[i];
        int found = 0;
        switch (init) {
        case SERVICE_INIT_SYSTEMD:
            found = exists_in(root, systemd_dirs, COUNT(systemd_dirs), name, ".service");
            break;
        case SERVICE_INIT_SYSV:
        case SERVICE_INIT_OPENRC:
            found = exists_in(root, initd_dirs, COUNT(initd_dirs), name, "");
            break;
        case SERVICE_INIT_RUNIT:
            found = exists_in(root, runit_dirs, COUNT(runit_dirs), name, "");
            break;
        case SERVICE_INIT_S6:
            found = exists_in(root, s6_dirs, COUNT(s6_dirs), name, "");
            break;
        case SERVICE_INIT_DINIT:
            found = exists_in(root, dinit_dirs, COUNT(dinit_dirs), name, "");
            break;
        case SERVICE_INIT_BSDRC:
        case SERVICE_INIT_RCCTL:
            found = exists_in(root, bsdrc_dirs, COUNT(bsdrc_dirs), name, "");
            break;
        case SERVICE_INIT_LAUNCHD:
            found = info->launchd_job != NULL && exists(root, info->launchd_job);
            break;
        case SERVICE_INIT_NETBSDRC:
            found = exists_in(root, netbsd_dirs, COUNT(netbsd_dirs), name, "");
            break;
        }
        if (found) {
            return name;
        }
    }
    return NULL;
}

/* The daemon's pid from its pid file, when that process is still the
 * daemon; 0 otherwise. Every account can read both. */
static long pidfile_pid(const char *root, const ServiceInfo *info)
{
    if (info->pidfiles == NULL || info->process == NULL) {
        return 0;
    }
    for (size_t i = 0; info->pidfiles[i] != NULL; i++) {
        char path[1024];
        at(path, sizeof(path), root, info->pidfiles[i]);
        FILE *file = fopen(path, "r");
        if (file == NULL) {
            continue;
        }
        long pid = 0;
        int read_pid = fscanf(file, "%ld", &pid);
        fclose(file);
        if (read_pid != 1 || pid <= 0) {
            continue;
        }
        char comm_path[1100];
        snprintf(comm_path, sizeof(comm_path), "%s/proc/%ld/comm", root, pid);
        FILE *comm = fopen(comm_path, "r");
        if (comm == NULL) {
            continue;
        }
        char name[64] = "";
        if (fgets(name, sizeof(name), comm) == NULL) {
            name[0] = '\0';
        }
        fclose(comm);
        name[strcspn(name, "\n")] = '\0';
        if (strcmp(name, info->process) == 0) {
            return pid;
        }
    }
    return 0;
}

/* runit: the links in /etc/runit/runsvdir/default are those of every boot;
 * runsvdir watches Artix's /run/runit/service, Void's /var/service, which
 * on Void is that directory itself. */
#define RUNIT_BOOT_DIR "/etc/runit/runsvdir/default"

static const char *runit_live_dir(const char *root)
{
    if (exists(root, "/run/runit/service")) {
        return "/run/runit/service";
    }
    if (exists(root, "/var/service")) {
        return "/var/service";
    }
    return "/service";
}

static int same_dir(const char *a, const char *b)
{
    struct stat sa, sb;
    return stat(a, &sa) == 0 && stat(b, &sb) == 0 && sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino;
}

static int runit_running(const char *root, const char *name)
{
    char path[1024];
    char stat_path[1300];
    at(path, sizeof(path), root, runit_live_dir(root));
    snprintf(stat_path, sizeof(stat_path), "%s/%s/supervise/stat", path, name);
    FILE *file = fopen(stat_path, "r");
    if (file == NULL) {
        return 0;
    }
    char state[16] = "";
    if (fgets(state, sizeof(state), file) == NULL) {
        state[0] = '\0';
    }
    fclose(file);
    return strncmp(state, "run", 3) == 0;
}

static int runit_link(const char *dir, const char *name, const char *target)
{
    char link_path[1300];
    snprintf(link_path, sizeof(link_path), "%s/%s", dir, name);
    if (symlink(target, link_path) != 0 && errno != EEXIST) {
        return -1;
    }
    return 0;
}

static int runit_unlink(const char *dir, const char *name)
{
    char link_path[1300];
    snprintf(link_path, sizeof(link_path), "%s/%s", dir, name);
    if (unlink(link_path) != 0 && errno != ENOENT) {
        return -1;
    }
    return 0;
}

static int runit_set(const char *root, const char *name, int enable, ServiceRunner run, void *ctx)
{
    char boot[1024], live[1024], service[1300];
    at(boot, sizeof(boot), root, RUNIT_BOOT_DIR);
    at(live, sizeof(live), root, runit_live_dir(root));
    snprintf(service, sizeof(service), "%s/%s", live, name);
    int separate = access(live, F_OK) == 0 && !same_dir(live, boot);
    if (enable) {
        char sv[1024] = "";
        for (size_t i = 0; i < COUNT(runit_dirs); i++) {
            char path[512];
            snprintf(path, sizeof(path), "%s/%s", runit_dirs[i], name);
            if (exists(root, path)) {
                at(sv, sizeof(sv), root, path);
                break;
            }
        }
        if (sv[0] == '\0') {
            return -1;
        }
        if (runit_link(boot, name, sv) != 0 || (separate && runit_link(live, name, sv) != 0)) {
            return -1;
        }
        /* runsvdir starts a new link within seconds; one taken down
         * before comes up again with this. */
        char *const up[] = { "sv", "up", service, NULL };
        run(up, NULL, 0, ctx);
        return 0;
    }
    char *const down[] = { "sv", "down", service, NULL };
    run(down, NULL, 0, ctx);
    if (runit_unlink(boot, name) != 0 || (separate && runit_unlink(live, name) != 0)) {
        return -1;
    }
    return 0;
}

static int s6_running(const char *name, ServiceRunner run, void *ctx)
{
    char out[8192];
    char *const list[] = { "s6-rc", "-a", "list", NULL };
    if (run(list, out, sizeof(out), ctx) != 0) {
        return 0;
    }
    size_t length = strlen(name);
    for (char *line = out; line != NULL && *line != '\0';) {
        char *end = strchr(line, '\n');
        size_t line_length = end ? (size_t)(end - line) : strlen(line);
        if (line_length == length && strncmp(line, name, length) == 0) {
            return 1;
        }
        line = end ? end + 1 : NULL;
    }
    return 0;
}

static int s6_set(const char *root, const char *name, int enable, ServiceRunner run, void *ctx)
{
    char contents[1024];
    char boot[1300];
    at(contents, sizeof(contents), root, "/etc/s6/adminsv/default/contents.d");
    snprintf(boot, sizeof(boot), "%s/%s", contents, name);
    /* The default bundle is what starts at boot; s6-db-reload compiles it
     * into the database the next boot uses. */
    if (enable) {
        mkdir(contents, 0755);
        int fd = open(boot, O_WRONLY | O_CREAT, 0644);
        if (fd < 0) {
            return -1;
        }
        close(fd);
    } else if (unlink(boot) != 0 && errno != ENOENT) {
        return -1;
    }
    char *const reload[] = { "s6-db-reload", NULL };
    if (run(reload, NULL, 0, ctx) != 0) {
        return -1;
    }
    char *const change[] = { "s6-rc", enable ? "-u" : "-d", "change", (char *)name, NULL };
    return run(change, NULL, 0, ctx) == 0 ? 0 : -1;
}

static void unit_name(char *buf, size_t size, const char *name)
{
    snprintf(buf, size, "%s.service", name);
}

static void initd_script(char *buf, size_t size, const char *root, const char *name)
{
    snprintf(buf, size, "%s/etc/init.d/%s", root, name);
}

static int launchd_running(const char *root, const ServiceInfo *info, ServiceRunner run, void *ctx)
{
    /* launchctl list would say whether the job is loaded, but only to
     * root. A job with KeepAlive runs while it is loaded, and its pid
     * file names the process. -a because pgrep leaves out its own
     * ancestors, and this runs under sshd whenever the pane is used over
     * ssh. */
    if (info->launchd_pidfile == NULL) {
        return -1;
    }
    char pidfile[1024];
    at(pidfile, sizeof(pidfile), root, info->launchd_pidfile);
    if (access(pidfile, F_OK) != 0) {
        return errno == ENOENT ? 0 : -1;
    }
    char *const argv[] = { "pgrep", "-q", "-a", "-F", pidfile, "-x", (char *)info->process, NULL };
    int rc = run(argv, NULL, 0, ctx);
    return rc == 0 ? 1 : rc == 1 ? 0 : -1;
}

int service_running(ServiceInit init, const char *root, const ServiceInfo *info,
                    ServiceRunner run, void *ctx)
{
    if (init == SERVICE_INIT_LAUNCHD) {
        return launchd_running(root, info, run, ctx);
    }
    if (init != SERVICE_INIT_BSDRC && init != SERVICE_INIT_RCCTL && init != SERVICE_INIT_NETBSDRC
        && pidfile_pid(root, info) > 0) {
        return 1;
    }
    const char *found = service_name(init, root, info);
    char *name = (char *)(found ? found : info->names[0]);
    switch (init) {
    case SERVICE_INIT_SYSTEMD: {
        char unit[256];
        unit_name(unit, sizeof(unit), name);
        char *const service[] = { "systemctl", "is-active", "--quiet", unit, NULL };
        if (run(service, NULL, 0, ctx) == 0) {
            return 1;
        }
        /* A socket unit starts the service with the first connection. */
        if (info->systemd_socket != NULL
            && exists_in(root, systemd_dirs, COUNT(systemd_dirs), info->systemd_socket, "")) {
            char *const socket[] = { "systemctl", "is-active", "--quiet", (char *)info->systemd_socket, NULL };
            return run(socket, NULL, 0, ctx) == 0;
        }
        return 0;
    }
    case SERVICE_INIT_SYSV: {
        char script[1024];
        initd_script(script, sizeof(script), root, name);
        char *const argv[] = { script, "status", NULL };
        return found != NULL && run(argv, NULL, 0, ctx) == 0;
    }
    case SERVICE_INIT_OPENRC: {
        char *const argv[] = { "rc-service", name, "status", NULL };
        return found != NULL && run(argv, NULL, 0, ctx) == 0;
    }
    case SERVICE_INIT_RUNIT:
        return runit_running(root, name);
    case SERVICE_INIT_S6:
        return s6_running(name, run, ctx);
    case SERVICE_INIT_DINIT: {
        char *const argv[] = { "dinitctl", "is-started", name, NULL };
        return run(argv, NULL, 0, ctx) == 0;
    }
    case SERVICE_INIT_BSDRC: {
        /* onestatus, because status refuses (exit 1) unless the service is
         * enabled in rc.conf, so a daemon started by hand would be reported
         * as stopped. */
        char *const argv[] = { "service", name, "onestatus", NULL };
        int rc = run(argv, NULL, 0, ctx);
        return rc == 0 ? 1 : rc < 0 ? -1 : 0;
    }
    case SERVICE_INIT_RCCTL: {
        char *const argv[] = { "rcctl", "check", name, NULL };
        int rc = run(argv, NULL, 0, ctx);
        return rc == 0 ? 1 : rc < 0 ? -1 : 0;
    }
    case SERVICE_INIT_NETBSDRC: {
        /* onestatus, for the same reason as on FreeBSD. */
        char *const argv[] = { "service", name, "onestatus", NULL };
        int rc = run(argv, NULL, 0, ctx);
        return rc == 0 ? 1 : rc < 0 ? -1 : 0;
    }
    case SERVICE_INIT_LAUNCHD:
        break;
    }
    return -1;
}

/* Sets name=YES or name=NO in root's /etc/rc.conf, which NetBSD has no
 * command for: every other line stays, an earlier setting of the name is
 * replaced where it was, and a new one is added at the end. */
static int netbsd_rc_conf(const char *root, const char *name, int enable)
{
    char path[1024], temp[1100];
    at(path, sizeof(path), root, "/etc/rc.conf");
    snprintf(temp, sizeof(temp), "%s.gershwin", path);
    size_t length = strlen(name);
    FILE *in = fopen(path, "r");
    FILE *out = fopen(temp, "w");
    if (out == NULL) {
        if (in != NULL) {
            fclose(in);
        }
        return -1;
    }
    int written = 0;
    char line[1024];
    while (in != NULL && fgets(line, sizeof(line), in) != NULL) {
        const char *start = line + strspn(line, " \t");
        if (strncmp(start, name, length) == 0 && start[length] == '=') {
            if (!written) {
                fprintf(out, "%s=%s\n", name, enable ? "YES" : "NO");
                written = 1;
            }
            continue;
        }
        fputs(line, out);
    }
    if (!written) {
        fprintf(out, "%s=%s\n", name, enable ? "YES" : "NO");
    }
    if (in != NULL) {
        struct stat info;
        if (fstat(fileno(in), &info) == 0) {
            fchmod(fileno(out), info.st_mode & 07777);
        }
        fclose(in);
    }
    if (fclose(out) != 0 || rename(temp, path) != 0) {
        unlink(temp);
        return -1;
    }
    return 0;
}

/* The first command with the conf one, so a refusal to record the choice
 * counts; starting what runs or stopping what does not is no failure. */
static int conf_and_now(char *const conf[], char *const now[], int enable, ServiceRunner run, void *ctx)
{
    int conf_rc;
    if (enable) {
        conf_rc = run(conf, NULL, 0, ctx);
        run(now, NULL, 0, ctx);
    } else {
        run(now, NULL, 0, ctx);
        conf_rc = run(conf, NULL, 0, ctx);
    }
    return conf_rc == 0 ? 0 : -1;
}

int service_set(ServiceInit init, const char *root, const ServiceInfo *info, int enable,
                ServiceRunner run, void *ctx)
{
    const char *found = service_name(init, root, info);
    if (found == NULL) {
        /* Nothing to stop where the service is not installed. */
        return enable ? -1 : 0;
    }
    char *name = (char *)found;
    switch (init) {
    case SERVICE_INIT_SYSTEMD: {
        char unit[256];
        unit_name(unit, sizeof(unit), name);
        char *const argv[] = { "systemctl", enable ? "enable" : "disable", "--now", unit, NULL };
        int rc = run(argv, NULL, 0, ctx);
        if (!enable && info->systemd_socket != NULL
            && exists_in(root, systemd_dirs, COUNT(systemd_dirs), info->systemd_socket, "")) {
            /* Else the next connection would start it again. */
            char *const socket[] = { "systemctl", "disable", "--now", (char *)info->systemd_socket, NULL };
            if (run(socket, NULL, 0, ctx) != 0) {
                rc = -1;
            }
        }
        return rc == 0 ? 0 : -1;
    }
    case SERVICE_INIT_SYSV: {
        char script[1024];
        initd_script(script, sizeof(script), root, name);
        char *const now[] = { script, enable ? "start" : "stop", NULL };
        int rc = run(now, NULL, 0, ctx);
        /* At boot too; a system without update-rc.d keeps its links. */
        char *const boot[] = { "update-rc.d", name, enable ? "enable" : "disable", NULL };
        run(boot, NULL, 0, ctx);
        return rc == 0 ? 0 : -1;
    }
    case SERVICE_INIT_OPENRC: {
        char *const boot[] = { "rc-update", enable ? "add" : "del", name, "default", NULL };
        char *const now[] = { "rc-service", name, enable ? "start" : "stop", NULL };
        /* rc-update del fails when the service was not in the runlevel,
         * which is what was asked for. */
        int boot_rc = run(boot, NULL, 0, ctx);
        int rc = run(now, NULL, 0, ctx);
        if (enable && boot_rc != 0) {
            return -1;
        }
        return rc == 0 ? 0 : -1;
    }
    case SERVICE_INIT_RUNIT:
        return runit_set(root, name, enable, run, ctx);
    case SERVICE_INIT_S6:
        return s6_set(root, name, enable, run, ctx);
    case SERVICE_INIT_DINIT: {
        if (enable) {
            /* enable starts it as well. */
            char *const argv[] = { "dinitctl", "enable", name, NULL };
            return run(argv, NULL, 0, ctx) == 0 ? 0 : -1;
        }
        char *const stop[] = { "dinitctl", "stop", name, NULL };
        char *const disable[] = { "dinitctl", "disable", name, NULL };
        int stop_rc = run(stop, NULL, 0, ctx);
        int disable_rc = run(disable, NULL, 0, ctx);
        /* Each fails when there was nothing to do. */
        return stop_rc == 0 || disable_rc == 0 ? 0 : -1;
    }
    case SERVICE_INIT_BSDRC: {
        char setting[128];
        snprintf(setting, sizeof(setting), "%s_enable=%s", name, enable ? "YES" : "NO");
        char *const conf[] = { "sysrc", setting, NULL };
        char *const now[] = { "service", name, enable ? "start" : "stop", NULL };
        return conf_and_now(conf, now, enable, run, ctx);
    }
    case SERVICE_INIT_RCCTL: {
        char *const conf[] = { "rcctl", enable ? "enable" : "disable", name, NULL };
        char *const now[] = { "rcctl", enable ? "start" : "stop", name, NULL };
        return conf_and_now(conf, now, enable, run, ctx);
    }
    case SERVICE_INIT_NETBSDRC: {
        /* As conf_and_now: a refusal to record the choice counts, starting
         * what runs or stopping what does not is no failure. */
        char *const now[] = { "service", name, enable ? "start" : "stop", NULL };
        int conf_rc;
        if (enable) {
            conf_rc = netbsd_rc_conf(root, name, 1);
            run(now, NULL, 0, ctx);
        } else {
            run(now, NULL, 0, ctx);
            conf_rc = netbsd_rc_conf(root, name, 0);
        }
        return conf_rc;
    }
    case SERVICE_INIT_LAUNCHD: {
        /* -w records the choice in launchd's overrides, so it lasts across
         * reboots. */
        char *const argv[] = { "launchctl", enable ? "load" : "unload", "-w", (char *)info->launchd_job, NULL };
        return run(argv, NULL, 0, ctx) == 0 ? 0 : -1;
    }
    }
    return -1;
}

int service_reload(ServiceInit init, const char *root, const ServiceInfo *info,
                   ServiceRunner run, void *ctx)
{
    int running = service_running(init, root, info, run, ctx);
    if (running <= 0) {
        return running == 0 ? 0 : -1;
    }
    const char *found = service_name(init, root, info);
    char *name = (char *)(found ? found : info->names[0]);
    switch (init) {
    case SERVICE_INIT_SYSTEMD: {
        char unit[256];
        unit_name(unit, sizeof(unit), name);
        char *const argv[] = { "systemctl", "reload", unit, NULL };
        return run(argv, NULL, 0, ctx) == 0 ? 0 : -1;
    }
    case SERVICE_INIT_BSDRC:
    case SERVICE_INIT_NETBSDRC: {
        char *const argv[] = { "service", name, "reload", NULL };
        return run(argv, NULL, 0, ctx) == 0 ? 0 : -1;
    }
    case SERVICE_INIT_RCCTL: {
        char *const argv[] = { "rcctl", "reload", name, NULL };
        return run(argv, NULL, 0, ctx) == 0 ? 0 : -1;
    }
    case SERVICE_INIT_LAUNCHD: {
        /* launchd has no reload. */
        char pidfile[1024];
        at(pidfile, sizeof(pidfile), root, info->launchd_pidfile);
        char *const argv[] = { "pkill", "-HUP", "-a", "-F", pidfile, "-x", (char *)info->process, NULL };
        return run(argv, NULL, 0, ctx) == 0 ? 0 : -1;
    }
    default: {
        /* What the reload of each of the other init systems does. */
        long pid = pidfile_pid(root, info);
        if (pid <= 0) {
            return -1;
        }
        return kill((pid_t)pid, SIGHUP) == 0 ? 0 : -1;
    }
    }
}
