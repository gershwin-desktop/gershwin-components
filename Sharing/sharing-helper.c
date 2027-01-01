/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Sharing Helper - Privileged operations for Sharing preference pane
 * 
 * This is a standalone C program that performs operations requiring root privileges.
 * It can be called via sudo/doas or installed as setuid root.
 * 
 * Supported platforms: Linux (systemd and other init systems such as in Devuan, Artix), FreeBSD, OpenBSD, NetBSD
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <signal.h>
#include <syslog.h>
#include <ctype.h>
#include <sys/wait.h>
#include <errno.h>

#include "sshd-x11.h"
#include "nextbsd.h"
#include "publishd-core.h"
#include "service-control.h"

#define MAX_HOSTNAME_LEN 256

/* Platform detection */
#if defined(__linux__)
#define PLATFORM_LINUX 1
#elif defined(__FreeBSD__)
#define PLATFORM_FREEBSD 1
#elif defined(__OpenBSD__)
#define PLATFORM_OPENBSD 1
#elif defined(__NetBSD__)
#define PLATFORM_NETBSD 1
#endif

/* Validate hostname according to RFC 1123 */
static int validate_hostname(const char *hostname)
{
    size_t len = strlen(hostname);
    
    if (len == 0 || len > 63) {
        return 0;
    }
    
    /* Cannot start or end with hyphen */
    if (hostname[0] == '-' || hostname[len-1] == '-') {
        return 0;
    }
    
    /* Only alphanumeric and hyphen allowed */
    for (size_t i = 0; i < len; i++) {
        if (!isalnum(hostname[i]) && hostname[i] != '-') {
            return 0;
        }
    }
    
    return 1;
}

#ifdef PLATFORM_LINUX
/* systemd manages the services only when it booted the system, which it
 * marks with this directory (sd_booted). A sysvinit system can have
 * systemctl installed, and every command of it then fails, which left a
 * service running that the pane had been told to stop. */
static int systemd_running(void)
{
    return access("/run/systemd/system", F_OK) == 0;
}
#endif

/* NextBSD's clang also defines __FreeBSD__, so only the running system can
 * tell the two apart. */
static int running_on_nextbsd(void)
{
    struct utsname buf;

    if (uname(&buf) != 0) {
        perror("uname");
        exit(1);
    }
    return nextbsd_is_sysname(buf.sysname);
}

/* The name the machine goes by: its ComputerName, or without one the name
 * hostnamed chose from DHCP, reverse DNS or Bonjour, which is the one in
 * effect. */
static void nextbsd_computer_name(char *name, size_t size)
{
    char output[512];
    struct utsname buf;
    FILE *p = popen(COMPUTER_NAME_SCUTIL " --get ComputerName 2>&1", "r");

    if (p == NULL) {
        perror("popen " COMPUTER_NAME_SCUTIL);
        exit(1);
    }
    size_t n = fread(output, 1, sizeof(output) - 1, p);
    output[n] = '\0';
    int status = pclose(p);
    if (status == -1 || !WIFEXITED(status)) {
        fprintf(stderr, "scutil --get ComputerName did not finish\n");
        exit(1);
    }

    switch (computer_name_parse_scutil_get("ComputerName", output, WEXITSTATUS(status),
                                           name, size)) {
    case COMPUTER_NAME_SET:
        return;
    case COMPUTER_NAME_NOT_SET:
        if (uname(&buf) != 0 || strlen(buf.nodename) >= size) {
            fprintf(stderr, "Failed to get hostname\n");
            exit(1);
        }
        strcpy(name, buf.nodename);
        return;
    case COMPUTER_NAME_ERROR:
        break;
    }
    fprintf(stderr, "scutil --get ComputerName failed: %s\n", output);
    exit(1);
}

/* Runs a program without a shell and returns its exit status, or -1 when it
 * could not be run or did not exit normally. */
static int run_program(const char *path, char *const argv[])
{
    int status;
    pid_t pid = fork();

    if (pid < 0) {
        perror("fork");
        return -1;
    }
    if (pid == 0) {
        execv(path, argv);
        perror(path);
        _exit(127);
    }
    if (waitpid(pid, &status, 0) != pid || !WIFEXITED(status)) {
        return -1;
    }
    return WEXITSTATUS(status);
}

/* sshd on NextBSD advertises _ssh._tcp itself (sshd-mdns-register), but not
 * SFTP, so that one is ours. */
#define NEXTBSD_SFTP_SERVICE "io.github.gershwin-desktop.sharing.sftp.plist"
#define NEXTBSD_SFTP_SERVICE_FILE NEXTBSD_SERVICES_DIR "/" NEXTBSD_SFTP_SERVICE

static int make_dir(const char *path)
{
    if (mkdir(path, 0755) != 0 && errno != EEXIST) {
        perror(path);
        return -1;
    }
    return 0;
}

/* Written beside the target and renamed over it, because mDNSResponder watches
 * the directory and must never read half a file; it skips names starting with
 * a dot, so the temporary file is never advertised. */
static int nextbsd_write_service(const char *filename, const char *type, int port)
{
    char plist[2048];
    char path[512];
    char tmp[512];
    FILE *f;

    if (nextbsd_service_plist(type, port, plist, sizeof(plist)) != 0) {
        fprintf(stderr, "Cannot advertise %s on port %d\n", type, port);
        return -1;
    }
    if (make_dir(NEXTBSD_MDNS_PREFS_DIR) != 0 || make_dir(NEXTBSD_SERVICES_DIR) != 0) {
        return -1;
    }
    snprintf(path, sizeof(path), "%s/%s", NEXTBSD_SERVICES_DIR, filename);
    snprintf(tmp, sizeof(tmp), "%s/.%s.tmp", NEXTBSD_SERVICES_DIR, filename);
    f = fopen(tmp, "w");
    if (f == NULL) {
        perror(tmp);
        return -1;
    }
    if (fputs(plist, f) == EOF || fflush(f) != 0 || fsync(fileno(f)) != 0) {
        perror(tmp);
        fclose(f);
        unlink(tmp);
        return -1;
    }
    if (fclose(f) != 0 || chmod(tmp, 0644) != 0 || rename(tmp, path) != 0) {
        perror(path);
        unlink(tmp);
        return -1;
    }
    return 0;
}

static int nextbsd_remove_service(const char *filename)
{
    char path[512];

    snprintf(path, sizeof(path), "%s/%s", NEXTBSD_SERVICES_DIR, filename);
    if (unlink(path) != 0 && errno != ENOENT) {
        perror(path);
        return -1;
    }
    return 0;
}

/* scutil saves the name in the configd preferences, which hostnamed reads at
 * every boot and on every change; hostnamed then sets the kernel hostname and
 * the Bonjour name itself, so nothing else is to be done here. */
static void set_computer_name_scutil(const char *hostname)
{
    char *const argv[] = { "scutil", "--set", "ComputerName", (char *)hostname, NULL };

    if (run_program(COMPUTER_NAME_SCUTIL, argv) != 0) {
        fprintf(stderr, "scutil --set ComputerName %s failed\n", hostname);
        syslog(LOG_ERR, "sharing-helper: scutil --set ComputerName %s failed", hostname);
        exit(1);
    }
    /* Advertisement files written by earlier versions store a name, which
     * this replaces. */
    if (access(NEXTBSD_SFTP_SERVICE_FILE, F_OK) == 0
        && nextbsd_write_service(NEXTBSD_SFTP_SERVICE, "_sftp-ssh._tcp", 22) != 0) {
        syslog(LOG_ERR, "sharing-helper: Could not rewrite the SFTP advertisement");
        exit(1);
    }
    syslog(LOG_INFO, "sharing-helper: ComputerName set to: %s", hostname);
    printf("Hostname set successfully\n");
    exit(0);
}

/* Get current hostname */
static void cmd_get_hostname(void)
{
    struct utsname buf;

    if (running_on_nextbsd()) {
        char name[MAX_HOSTNAME_LEN];
        nextbsd_computer_name(name, sizeof(name));
        printf("%s\n", name);
        exit(0);
    }
    
    if (uname(&buf) == 0) {
        printf("%s\n", buf.nodename);
        exit(0);
    } else {
        fprintf(stderr, "Failed to get hostname\n");
        exit(1);
    }
}

/* Set hostname */
static void cmd_set_hostname(const char *hostname)
{
    if (!validate_hostname(hostname)) {
        fprintf(stderr, "Invalid hostname format\n");
        syslog(LOG_ERR, "sharing-helper: Invalid hostname format: %s", hostname);
        exit(1);
    }
    
    syslog(LOG_INFO, "sharing-helper: Setting hostname to: %s", hostname);

    if (running_on_nextbsd()) {
        set_computer_name_scutil(hostname);
    }
    
#ifdef PLATFORM_LINUX
    /* Set hostname using sethostname() */
    if (sethostname(hostname, strlen(hostname)) != 0) {
        perror("sethostname");
        syslog(LOG_ERR, "sharing-helper: Failed to set hostname");
        exit(1);
    }
    
    /* Update /etc/hostname */
    FILE *f = fopen("/etc/hostname", "w");
    if (f) {
        fprintf(f, "%s\n", hostname);
        fclose(f);
    }
    
    /* Try to update /etc/hosts */
    char cmd[512];
    snprintf(cmd, sizeof(cmd), 
             "sed -i 's/127.0.1.1.*/127.0.1.1\\t%s/' /etc/hosts 2>/dev/null || true", 
             hostname);
    system(cmd);
    
#elif defined(PLATFORM_FREEBSD) || defined(PLATFORM_NETBSD)
    /* Set hostname using sethostname() */
    if (sethostname(hostname, strlen(hostname)) != 0) {
        perror("sethostname");
        syslog(LOG_ERR, "sharing-helper: Failed to set hostname");
        exit(1);
    }
    
    /* Update /etc/rc.conf */
    char cmd[512];
    snprintf(cmd, sizeof(cmd), 
             "sysrc hostname=\"%s\" || "
             "(grep -v '^hostname=' /etc/rc.conf > /tmp/rc.conf.tmp && "
             "echo 'hostname=\"%s\"' >> /tmp/rc.conf.tmp && "
             "mv /tmp/rc.conf.tmp /etc/rc.conf)",
             hostname, hostname);
    system(cmd);
    
#elif defined(PLATFORM_OPENBSD)
    /* Set hostname using sethostname() */
    if (sethostname(hostname, strlen(hostname)) != 0) {
        perror("sethostname");
        syslog(LOG_ERR, "sharing-helper: Failed to set hostname");
        exit(1);
    }
    
    /* Update /etc/myname */
    FILE *f = fopen("/etc/myname", "w");
    if (f) {
        fprintf(f, "%s\n", hostname);
        fclose(f);
    }
#endif

    /* Restart or notify the mDNS daemon so it picks up the new hostname.
     * Changing /etc/hostname + sethostname() does not propagate to
     * avahi-daemon or mDNSResponder automatically.  Try every available
     * service manager — SIGHUP via killall is a last resort because some
     * Avahi versions don't re-read the hostname on SIGHUP. */
#ifdef PLATFORM_LINUX
    system("systemctl restart avahi-daemon 2>/dev/null || "
           "systemctl restart systemd-resolved 2>/dev/null || "
           "service avahi-daemon restart 2>/dev/null || "
           "/etc/init.d/avahi-daemon restart 2>/dev/null || "
           "rc-service avahi-daemon restart 2>/dev/null || "
           "pkill -HUP -x avahi-daemon 2>/dev/null || true");
#elif defined(PLATFORM_FREEBSD) || defined(PLATFORM_NETBSD)
    system("/usr/sbin/service avahi-daemon restart 2>/dev/null || "
           "/usr/sbin/service mdnsd restart 2>/dev/null || "
           "pkill -HUP -x avahi-daemon mdnsd mDNSResponder 2>/dev/null || true");
#elif defined(PLATFORM_OPENBSD)
    system("/usr/sbin/rcctl restart avahi_daemon 2>/dev/null || "
           "pkill -HUP -x avahi-daemon mdnsd mDNSResponder 2>/dev/null || true");
#endif

    /* Also try to explicitly publish the new hostname address so it
     * resolves immediately even if Avahi's hostname registration
     * hasn't picked up the change yet.  This runs as a background
     * daemon that survives the helper's exit. */
    system("avahi-publish-address -s $(hostname) "
           "$(hostname -I 2>/dev/null | cut -d' ' -f1) "
           ">/dev/null 2>&1 &");

    syslog(LOG_INFO, "sharing-helper: Hostname set to: %s", hostname);
    printf("Hostname set successfully\n");
    exit(0);
}

/* Check if a binary exists in PATH using POSIX command -v for portability.
 * Falls back to checking common paths in case PATH is minimal
 * (e.g., GUI apps on some BSD systems). */
static int binary_exists(const char *name)
{
    char cmd[256];
    snprintf(cmd, sizeof(cmd), "command -v %s >/dev/null 2>&1", name);
    if (system(cmd) == 0) {
        return 1;
    }
    /* Fallback: check common directories directly */
    const char *prefixes[] = {
        "/usr/bin/", "/usr/sbin/",
        "/usr/local/bin/", "/usr/local/sbin/",
        "/bin/", "/sbin/", NULL
    };
    char path[512];
    for (int i = 0; prefixes[i] != NULL; i++) {
        snprintf(path, sizeof(path), "%s%s", prefixes[i], name);
        if (access(path, X_OK) == 0) {
            return 1;
        }
    }
    return 0;
}

/* Check if SFTP subsystem is configured in sshd_config (shared helper) */
static int sftp_subsystem_configured(void)
{
    const char *sshd_config_paths[] = {
        "/etc/ssh/sshd_config",
        "/usr/local/etc/ssh/sshd_config",
        NULL
    };
    for (int i = 0; sshd_config_paths[i] != NULL; i++) {
        FILE *f = fopen(sshd_config_paths[i], "r");
        if (f) {
            char line[512];
            while (fgets(line, sizeof(line), f)) {
                char *p = line;
                while (*p == ' ' || *p == '\t') p++;
                if (*p == '#' || *p == '\n') continue;
                if (strncmp(p, "Subsystem", 9) == 0) {
                    p += 9;
                    while (*p == ' ' || *p == '\t') p++;
                    if (strncmp(p, "sftp", 4) == 0) {
                        fclose(f);
                        return 1;
                    }
                }
            }
            fclose(f);
        }
    }
    return 0;
}

/* Check if a service is running */
static int check_service_running(const char *service)
{
#ifdef PLATFORM_LINUX
    char cmd[256];
    
    /* Try systemctl first (systemd) */
    snprintf(cmd, sizeof(cmd), "systemctl is-active %s >/dev/null 2>&1", service);
    if (system(cmd) == 0) {
        return 1;
    }
    
    /* Fall back to service command (sysvinit/upstart) */
    snprintf(cmd, sizeof(cmd), "service %s status >/dev/null 2>&1", service);
    if (system(cmd) == 0) {
        return 1;
    }
    
    /* Check if init script exists and try it directly */
    snprintf(cmd, sizeof(cmd), "/etc/init.d/%s status >/dev/null 2>&1", service);
    return (system(cmd) == 0);
    
#elif defined(PLATFORM_FREEBSD) || defined(PLATFORM_NETBSD)
    char cmd[256];
    /* Use full path to avoid PATH issues in GUI context. onestatus, because
     * status refuses to run (exit 1) unless the service is enabled in
     * rc.conf, so a daemon started by hand would be reported as stopped. */
    snprintf(cmd, sizeof(cmd), "/usr/sbin/service %s onestatus >/dev/null 2>&1", service);
    return (system(cmd) == 0);

#elif defined(PLATFORM_OPENBSD)
    char cmd[256];
    /* Use full path to avoid PATH issues in GUI context */
    snprintf(cmd, sizeof(cmd), "/usr/sbin/rcctl check %s >/dev/null 2>&1", service);
    return (system(cmd) == 0);
#endif
    return 0;
}

/* The init system of the computer, asked once. */
static ServiceInit init_system(void)
{
    static int known = 0;
    static ServiceInit init;
    if (!known) {
        init = service_detect("");
        known = 1;
    }
    return init;
}

static const char *const sshd_names[] = { "ssh", "sshd", NULL };
static const char *const sshd_pidfiles[] = { "/run/sshd.pid", "/var/run/sshd.pid", NULL };
static const ServiceInfo sshd_service = {
    .names = sshd_names,
    .process = "sshd",
    .pidfiles = sshd_pidfiles,
    /* Ubuntu starts sshd with the first connection. */
    .systemd_socket = "ssh.socket",
    .launchd_job = "/System/Library/LaunchDaemons/com.openssh.sshd.plist",
    .launchd_pidfile = "/var/run/sshd.pid",
};

static int sshd_running(void)
{
    int running = service_running(init_system(), "", &sshd_service, service_exec, NULL);
    if (running < 0) {
        fprintf(stderr, "could not tell whether sshd runs\n");
        exit(1);
    }
    return running;
}

static int sshd_set(int enable)
{
    if (service_set(init_system(), "", &sshd_service, enable, service_exec, NULL) != 0) {
        fprintf(stderr, "sshd could not be %s\n", enable ? "started" : "stopped");
        syslog(LOG_ERR, "sharing-helper: SSH service could not be %s", enable ? "started" : "stopped");
        return -1;
    }
    syslog(LOG_INFO, "sharing-helper: SSH service %s", enable ? "started" : "stopped");
    return 0;
}

/* SSH status */
static void cmd_ssh_status(void)
{
    if (sshd_running()) {
        printf("running\n");
    } else {
        printf("stopped\n");
    }
    exit(0);
}

/* SSH installed */
static void cmd_ssh_installed(void)
{
    if (binary_exists("sshd")) {
        printf("installed\n");
    } else {
        printf("not-installed\n");
    }
    exit(0);
}

/* Start SSH, also at every boot. */
static void cmd_ssh_start(void)
{
    exit(sshd_set(1) == 0 ? 0 : 1);
}

/* Stop SSH, also at boot. */
static void cmd_ssh_stop(void)
{
    if (sshd_set(0) != 0) {
        exit(1);
    }
    /* SFTP is served by sshd, so its advertisement goes with it. */
    if (running_on_nextbsd() && nextbsd_remove_service(NEXTBSD_SFTP_SERVICE) != 0) {
        exit(1);
    }
    exit(0);
}

/* VNC status - checks for various VNC servers */
/* X11 forwarding - the X11Forwarding directive of sshd_config */

static const char *find_sshd(void)
{
    static const char *candidates[] = {
        "/usr/sbin/sshd", "/usr/local/sbin/sshd",
        "/usr/bin/sshd", "/usr/local/bin/sshd", NULL
    };
    for (int i = 0; candidates[i] != NULL; i++) {
        if (access(candidates[i], X_OK) == 0) {
            return candidates[i];
        }
    }
    return NULL;
}

/* The configuration belongs to the sshd that is installed: one from the
 * ports/packages tree reads /usr/local/etc/ssh, the base system one /etc/ssh. */
static const char *sshd_config_path(const char *sshd)
{
    return strncmp(sshd, "/usr/local/", 11) == 0
        ? "/usr/local/etc/ssh/sshd_config" : "/etc/ssh/sshd_config";
}

/* sshd reads its configuration at start and on SIGHUP only, so a running
 * daemon has to be told; new sessions then see the change while existing ones
 * are not dropped.  Returns 0 on success. */
static int reload_sshd(void)
{
    return service_reload(init_system(), "", &sshd_service, service_exec, NULL) == 0 ? 0 : 1;
}

static int validate_with_sshd(const char *path, void *ctx)
{
    const char *sshd = ctx;
    pid_t pid = fork();
    if (pid < 0) {
        return -1;
    }
    if (pid == 0) {
        freopen("/dev/null", "w", stdout);
        execl(sshd, "sshd", "-t", "-f", path, (char *)NULL);
        _exit(127);
    }
    int status;
    if (waitpid(pid, &status, 0) < 0) {
        return -1;
    }
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 0 : -1;
}

static void cmd_x11_installed(void)
{
    const char *sshd = find_sshd();
    if (sshd && access(sshd_config_path(sshd), R_OK) == 0 && binary_exists("xauth")) {
        printf("installed\n");
    } else {
        printf("not-installed\n");
    }
    exit(0);
}

static void cmd_x11_status(void)
{
    const char *sshd = find_sshd();
    int enabled;
    char err[512];

    if (!sshd) {
        fprintf(stderr, "sshd not found\n");
        exit(1);
    }
    if (sshd_x11_read_file(sshd_config_path(sshd), &enabled, err, sizeof(err)) != 0) {
        fprintf(stderr, "%s\n", err);
        exit(1);
    }
    printf("%s\n", enabled ? "enabled" : "disabled");
    exit(0);
}

static void cmd_x11_set(int enable)
{
    const char *sshd = find_sshd();
    int changed;
    char err[512];

    if (!sshd) {
        fprintf(stderr, "sshd not found\n");
        exit(1);
    }
    syslog(LOG_INFO, "sharing-helper: %s X11 forwarding", enable ? "Enabling" : "Disabling");
    if (sshd_x11_rewrite_file(sshd_config_path(sshd), enable, validate_with_sshd,
                              (void *)sshd, &changed, err, sizeof(err)) != 0) {
        fprintf(stderr, "%s\n", err);
        syslog(LOG_ERR, "sharing-helper: X11 forwarding: %s", err);
        exit(1);
    }
    if (changed && reload_sshd() != 0) {
        fprintf(stderr, "Configuration written but sshd could not be reloaded\n");
        syslog(LOG_ERR, "sharing-helper: sshd reload failed");
        exit(1);
    }
    exit(0);
}

static void cmd_vnc_status(void)
{
    int running = 0;
    
#ifdef PLATFORM_LINUX
    /* Check for various VNC services */
    running = check_service_running("vncserver@:1.service") ||
              check_service_running("x11vnc.service") ||
              check_service_running("tigervncserver@:1.service") ||
              check_service_running("tightvncserver@:1.service");
    
    /* Also check for running VNC processes */
    if (!running) {
        running = (system("pgrep -x Xvnc >/dev/null 2>&1") == 0) ||
                  (system("pgrep -x x11vnc >/dev/null 2>&1") == 0);
    }
#else
    /* Check for VNC processes on BSD systems */
    running = (system("pgrep -x Xvnc >/dev/null 2>&1") == 0) ||
              (system("pgrep -x x11vnc >/dev/null 2>&1") == 0);
#endif
    
    if (running) {
        printf("running\n");
    } else {
        printf("stopped\n");
    }
    exit(0);
}

/* VNC installed */
static void cmd_vnc_installed(void)
{
    if (binary_exists("Xvnc") || binary_exists("x11vnc") || binary_exists("vncserver")) {
        printf("installed\n");
    } else {
        printf("not-installed\n");
    }
    exit(0);
}

/* Start VNC */
static void cmd_vnc_start(void)
{
    syslog(LOG_INFO, "sharing-helper: Starting VNC service");
    
#ifdef PLATFORM_LINUX
    /* Try systemctl first (systemd) */
    if (systemd_running()) {
        /* Try common VNC service names */
        if (system("systemctl start x11vnc.service >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
        if (system("systemctl start vncserver@:1.service >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
        if (system("systemctl start tigervncserver@:1.service >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    }
    
    /* Try service command (sysvinit/OpenRC/upstart) */
    if (system("service x11vnc start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    if (system("service vncserver start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    
    /* Try init scripts directly */
    if (system("test -x /etc/init.d/x11vnc && /etc/init.d/x11vnc start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    if (system("test -x /etc/init.d/vncserver && /etc/init.d/vncserver start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    
    /* Fall back to starting x11vnc directly if available */
    if (binary_exists("x11vnc")) {
        syslog(LOG_WARNING, "sharing-helper: No VNC service found, starting x11vnc directly");
        /* Try various auth locations */
        if (system("x11vnc -display :0 -auth /var/run/xauth -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
        if (system("x11vnc -display :0 -auth /var/run/lightdm/root/:0 -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
        if (system("x11vnc -display :0 -auth /run/user/$(id -u)/gdm/Xauthority -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
        if (system("x11vnc -display :0 -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
        if (system("x11vnc -display :0 -auth guess -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    } else if (binary_exists("vncserver")) {
        /* Try TigerVNC or TightVNC server */
        if (system("vncserver :1 >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    }
    
    fprintf(stderr, "Failed to start VNC server\n");
    syslog(LOG_ERR, "sharing-helper: Failed to start VNC server");
    exit(1);
    
#elif defined(PLATFORM_FREEBSD) || defined(PLATFORM_NETBSD)
    /* Try service command */
    if (system("service x11vnc start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    if (system("service vncserver start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    
    /* Try rc.d scripts directly */
    if (system("test -x /usr/local/etc/rc.d/x11vnc && /usr/local/etc/rc.d/x11vnc start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    if (system("test -x /etc/rc.d/vncserver && /etc/rc.d/vncserver start >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    
    /* Fall back to direct start */
    if (binary_exists("x11vnc")) {
        syslog(LOG_WARNING, "sharing-helper: No VNC service found, starting x11vnc directly");
        if (system("x11vnc -display :0 -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    } else if (binary_exists("vncserver")) {
        if (system("vncserver :1 >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    }
    
    fprintf(stderr, "Failed to start VNC server\n");
    syslog(LOG_ERR, "sharing-helper: Failed to start VNC server");
    exit(1);
    
#elif defined(PLATFORM_OPENBSD)
    /* Try rcctl */
    if (system("rcctl start x11vnc >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    if (system("rcctl start vncserver >/dev/null 2>&1") == 0) {
        goto vnc_started;
    }
    
    /* Fall back to direct start */
    if (binary_exists("x11vnc")) {
        syslog(LOG_WARNING, "sharing-helper: No VNC service found, starting x11vnc directly");
        if (system("x11vnc -display :0 -forever -bg -rfbport 5900 -nopw >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    } else if (binary_exists("vncserver")) {
        if (system("vncserver :1 >/dev/null 2>&1") == 0) {
            goto vnc_started;
        }
    }
    
    fprintf(stderr, "Failed to start VNC server\n");
    syslog(LOG_ERR, "sharing-helper: Failed to start VNC server");
    exit(1);
#endif

vnc_started:
    syslog(LOG_INFO, "sharing-helper: VNC service started");
    exit(0);
}

/* Stop VNC */
static void cmd_vnc_stop(void)
{
    syslog(LOG_INFO, "sharing-helper: Stopping VNC service");
    
#ifdef PLATFORM_LINUX
    /* Try systemctl first (systemd) */
    if (systemd_running()) {
        system("systemctl stop x11vnc.service >/dev/null 2>&1");
        system("systemctl stop vncserver@:1.service >/dev/null 2>&1");
        system("systemctl stop tigervncserver@:1.service >/dev/null 2>&1");
    }
    
    /* Try service command (sysvinit/OpenRC/upstart) */
    system("service x11vnc stop >/dev/null 2>&1");
    system("service vncserver stop >/dev/null 2>&1");
    
    /* Try init scripts directly */
    system("test -x /etc/init.d/x11vnc && /etc/init.d/x11vnc stop >/dev/null 2>&1");
    system("test -x /etc/init.d/vncserver && /etc/init.d/vncserver stop >/dev/null 2>&1");
    
    /* Kill any remaining VNC processes */
    system("pkill -x x11vnc >/dev/null 2>&1");
    system("pkill -x Xvnc >/dev/null 2>&1");
    
#elif defined(PLATFORM_FREEBSD) || defined(PLATFORM_NETBSD)
    /* Try service command */
    system("service x11vnc stop >/dev/null 2>&1");
    system("service vncserver stop >/dev/null 2>&1");
    
    /* Try rc.d scripts directly */
    system("test -x /usr/local/etc/rc.d/x11vnc && /usr/local/etc/rc.d/x11vnc stop >/dev/null 2>&1");
    system("test -x /etc/rc.d/vncserver && /etc/rc.d/vncserver stop >/dev/null 2>&1");
    
    /* Kill any remaining processes */
    system("pkill -x x11vnc >/dev/null 2>&1");
    system("pkill -x Xvnc >/dev/null 2>&1");
    system("vncserver -kill :1 >/dev/null 2>&1");
    
#elif defined(PLATFORM_OPENBSD)
    /* Try rcctl */
    system("rcctl stop x11vnc >/dev/null 2>&1");
    system("rcctl stop vncserver >/dev/null 2>&1");
    
    /* Kill any remaining processes */
    system("pkill -x x11vnc >/dev/null 2>&1");
    system("pkill -x Xvnc >/dev/null 2>&1");
    system("vncserver -kill :1 >/dev/null 2>&1");
#endif
    
    syslog(LOG_INFO, "sharing-helper: VNC service stopped");
    exit(0);
}

/* SFTP status - SFTP uses SSH daemon, but we check config for SFTP subsystem */
static void cmd_sftp_status(void)
{
    /* SFTP is typically enabled if SSH is running and SFTP subsystem is configured */
    /* Check if SSH is running first */
    if (!sshd_running()) {
        printf("stopped\n");
        exit(0);
    }

    if (running_on_nextbsd() && access(NEXTBSD_SFTP_SERVICE_FILE, F_OK) != 0) {
        printf("stopped\n");
        exit(0);
    }

    /* Check if SFTP subsystem is configured in sshd_config */
    if (sftp_subsystem_configured()) {
        printf("running\n");
    } else {
        printf("stopped\n");
    }
    exit(0);
}

/* SFTP installed */
static void cmd_sftp_installed(void)
{
    /* Check if sshd binary exists */
    if (!binary_exists("sshd")) {
        printf("not-installed\n");
        exit(0);
    }

    /* Check if SFTP subsystem is configured */
    if (sftp_subsystem_configured()) {
        printf("installed\n");
    } else {
        printf("not-installed\n");
    }
    exit(0);
}

/* Start SFTP - Ensures SSH is running and SFTP subsystem is enabled */
/* Turns SFTP on: sshd runs at boot, and on NextBSD the advertisement file
 * that publishd and mDNSResponder read exists. Without that file SFTP
 * stays unannounced even with sshd running, so both paths go through here. */
static int sftp_enable(void)
{
    if (sshd_set(1) != 0) {
        return 1;
    }
    if (running_on_nextbsd()) {
        return nextbsd_write_service(NEXTBSD_SFTP_SERVICE, "_sftp-ssh._tcp", 22) == 0 ? 0 : 1;
    }
    return 0;
}

static void cmd_sftp_start(void)
{
    syslog(LOG_INFO, "sharing-helper: Starting SFTP service");
    exit(sftp_enable());
}

/* Written once the defaults were applied, so that a later install does not
 * turn SSH back on after the user turned it off. */
#define APPLIED_DEFAULTS_MARKER "/var/lib/gershwin/sharing-defaults-applied"

/* File Sharing (SFTP) is on by default: sshd runs at boot, and its SFTP
 * subsystem advertises itself through publishd. Only the first install
 * applies this; afterwards the Sharing pane is the only switch. A system
 * without sshd, or one where it cannot be turned on now (an image built in
 * a chroot), keeps SSH and SFTP off and tries again at the next install;
 * the install itself goes on either way. */
static void cmd_apply_defaults(void)
{
    if (access(APPLIED_DEFAULTS_MARKER, F_OK) == 0) {
        exit(0);
    }
    if (!binary_exists("sshd")) {
        fprintf(stderr, "sharing-helper: sshd is not installed, File Sharing stays off\n");
        exit(0);
    }
    if (sftp_enable() != 0) {
        exit(1);
    }
    FILE *marker = fopen(APPLIED_DEFAULTS_MARKER, "w");
    if (marker == NULL) {
        syslog(LOG_ERR, "sharing-helper: cannot record the applied defaults");
        exit(1);
    }
    fclose(marker);
    exit(0);
}

/* Asks publishd to announce what changed now rather than at its next round.
 * Not an error when publishd is not running: the Sharing pane then
 * announces the service itself. */
static void cmd_publishd_kick(void)
{
    if (pd_pidfile_signal(PUBLISHD_PIDFILE, SIGHUP) != 0) {
        syslog(LOG_INFO, "sharing-helper: publishd is not running, nothing to kick");
    }
    exit(0);
}

/* Stop SFTP - We don't actually stop SSH, just note that SFTP won't be available */
static void cmd_sftp_stop(void)
{
    syslog(LOG_INFO, "sharing-helper: SFTP service stop requested (SSH remains running)");

    if (running_on_nextbsd()) {
        exit(nextbsd_remove_service(NEXTBSD_SFTP_SERVICE) == 0 ? 0 : 1);
    }
    /* SFTP uses SSH daemon - we don't stop SSH when SFTP is disabled */
    /* The service is controlled at the SSH level */
    exit(0);
}

/* The pane's other services. Each is one daemon, sometimes with a
 * companion that only some systems have as a service of its own (Samba's
 * nmbd, xrdp's session manager). */
typedef struct {
    const char *label;              /* in messages */
    const char *const *programs;    /* installed when any of them is */
    const ServiceInfo *service;
    const ServiceInfo *companion;   /* may be NULL */
    /* Started by hand, for this boot only, where the system has no
     * service for it; may be NULL. */
    const char *fallback;
    /* Its processes: running when one is, whatever started it, and
     * killed when it is stopped. */
    const char *const *processes;
} SharedService;

static const char *const netatalk_names[] = { "netatalk", NULL };
static const char *const netatalk_pidfiles[] = { "/run/netatalk.pid", "/var/run/netatalk.pid", NULL };
static const ServiceInfo netatalk_service = {
    .names = netatalk_names, .process = "netatalk", .pidfiles = netatalk_pidfiles,
};
static const char *const afp_programs[] = { "afpd", NULL };
static const char *const afp_processes[] = { "afpd", "cnid_metad", NULL };
static const SharedService afp_shared = {
    "AFP server (Netatalk)", afp_programs, &netatalk_service, NULL,
    "afpd -F /etc/netatalk/afp.conf >/dev/null 2>&1 &", afp_processes,
};

/* Debian and Void smbd, Arch smb, FreeBSD samba_server, Artix samba. */
static const char *const smbd_names[] = { "smbd", "smb", "samba_server", "samba", NULL };
static const char *const smbd_pidfiles[] = { "/run/samba/smbd.pid", "/var/run/samba/smbd.pid",
                                             "/run/smbd.pid", "/var/run/smbd.pid", NULL };
static const ServiceInfo smbd_service = {
    .names = smbd_names, .process = "smbd", .pidfiles = smbd_pidfiles,
};
static const char *const nmbd_names[] = { "nmbd", "nmb", NULL };
static const char *const nmbd_pidfiles[] = { "/run/samba/nmbd.pid", "/var/run/samba/nmbd.pid",
                                             "/run/nmbd.pid", "/var/run/nmbd.pid", NULL };
static const ServiceInfo nmbd_service = {
    .names = nmbd_names, .process = "nmbd", .pidfiles = nmbd_pidfiles,
};
static const char *const smb_programs[] = { "smbd", NULL };
static const char *const smb_processes[] = { "smbd", "nmbd", NULL };
static const SharedService smb_shared = {
    "Samba server", smb_programs, &smbd_service, &nmbd_service, NULL, smb_processes,
};

static const char *const nginx_names[] = { "nginx", NULL };
static const char *const nginx_pidfiles[] = { "/run/nginx.pid", "/var/run/nginx.pid", NULL };
static const ServiceInfo nginx_service = {
    .names = nginx_names, .process = "nginx", .pidfiles = nginx_pidfiles,
};
static const char *const web_programs[] = { "nginx", NULL };
static const char *const web_processes[] = { "nginx", NULL };
static const SharedService web_shared = {
    "nginx", web_programs, &nginx_service, NULL, "nginx >/dev/null 2>&1", web_processes,
};

/* The program is minidlnad on some systems, minidlna on others. */
static const char *const minidlna_names[] = { "minidlna", "minidlnad", NULL };
static const char *const minidlna_pidfiles[] = { "/run/minidlna/minidlna.pid", "/var/run/minidlna/minidlna.pid",
                                                 "/run/minidlna.pid", "/var/run/minidlna.pid", NULL };
static const ServiceInfo minidlna_service = {
    .names = minidlna_names, .process = "minidlnad", .pidfiles = minidlna_pidfiles,
};
static const char *const media_programs[] = { "minidlnad", "minidlna", NULL };
static const char *const media_processes[] = { "minidlnad", "minidlna", NULL };
static const SharedService media_shared = {
    "MiniDLNA", media_programs, &minidlna_service, NULL,
    "(minidlnad || minidlna) >/dev/null 2>&1 &", media_processes,
};

static const char *const xrdp_names[] = { "xrdp", NULL };
static const char *const xrdp_pidfiles[] = { "/run/xrdp/xrdp.pid", "/var/run/xrdp/xrdp.pid",
                                             "/run/xrdp.pid", "/var/run/xrdp.pid", NULL };
static const ServiceInfo xrdp_service = {
    .names = xrdp_names, .process = "xrdp", .pidfiles = xrdp_pidfiles,
};
static const char *const sesman_names[] = { "xrdp-sesman", NULL };
static const char *const sesman_pidfiles[] = { "/run/xrdp/xrdp-sesman.pid", "/var/run/xrdp/xrdp-sesman.pid",
                                               "/run/xrdp-sesman.pid", "/var/run/xrdp-sesman.pid", NULL };
static const ServiceInfo sesman_service = {
    .names = sesman_names, .process = "xrdp-sesman", .pidfiles = sesman_pidfiles,
};
static const char *const rdp_programs[] = { "xrdp", NULL };
static const char *const rdp_processes[] = { "xrdp", NULL };
static const SharedService rdp_shared = {
    "xrdp", rdp_programs, &xrdp_service, &sesman_service, "xrdp >/dev/null 2>&1 &", rdp_processes,
};

static int shared_installed(const SharedService *shared)
{
    for (size_t i = 0; shared->programs[i] != NULL; i++) {
        if (binary_exists(shared->programs[i])) {
            return 1;
        }
    }
    return 0;
}

static int process_running(const char *name)
{
    char *const argv[] = { "pgrep", "-x", (char *)name, NULL };
    return service_exec(argv, NULL, 0, NULL) == 0;
}

static void cmd_shared_status(const SharedService *shared)
{
    int running = service_running(init_system(), "", shared->service, service_exec, NULL) == 1;
    for (size_t i = 0; !running && shared->processes[i] != NULL; i++) {
        running = process_running(shared->processes[i]);
    }
    printf(running ? "running\n" : "stopped\n");
    exit(0);
}

static void cmd_shared_installed(const SharedService *shared)
{
    printf(shared_installed(shared) ? "installed\n" : "not-installed\n");
    exit(0);
}

/* Started now and at every boot; the companion first. */
static void cmd_shared_start(const SharedService *shared)
{
    syslog(LOG_INFO, "sharing-helper: Starting %s", shared->label);
    if (!shared_installed(shared)) {
        fprintf(stderr, "%s is not installed\n", shared->label);
        syslog(LOG_ERR, "sharing-helper: %s not found", shared->label);
        exit(1);
    }
    ServiceInit init = init_system();
    int rc;
    if (service_name(init, "", shared->service) != NULL) {
        if (shared->companion != NULL && service_name(init, "", shared->companion) != NULL) {
            service_set(init, "", shared->companion, 1, service_exec, NULL);
        }
        rc = service_set(init, "", shared->service, 1, service_exec, NULL);
    } else {
        rc = shared->fallback != NULL && system(shared->fallback) == 0 ? 0 : -1;
    }
    if (rc != 0) {
        fprintf(stderr, "Failed to start %s\n", shared->label);
        syslog(LOG_ERR, "sharing-helper: Failed to start %s", shared->label);
        exit(1);
    }
    syslog(LOG_INFO, "sharing-helper: %s started", shared->label);
    exit(0);
}

/* Stopped now and kept from starting at boot; the companion after it.
 * Processes started by hand, or left behind, go too. */
static void cmd_shared_stop(const SharedService *shared)
{
    syslog(LOG_INFO, "sharing-helper: Stopping %s", shared->label);
    ServiceInit init = init_system();
    int rc = service_set(init, "", shared->service, 0, service_exec, NULL);
    if (shared->companion != NULL
        && service_set(init, "", shared->companion, 0, service_exec, NULL) != 0) {
        rc = -1;
    }
    for (size_t i = 0; shared->processes[i] != NULL; i++) {
        char *const argv[] = { "pkill", "-x", (char *)shared->processes[i], NULL };
        service_exec(argv, NULL, 0, NULL);
    }
    if (rc != 0) {
        fprintf(stderr, "Failed to stop %s\n", shared->label);
        syslog(LOG_ERR, "sharing-helper: Failed to stop %s", shared->label);
        exit(1);
    }
    syslog(LOG_INFO, "sharing-helper: %s stopped", shared->label);
    exit(0);
}


/* Usage */
static void usage(const char *progname)
{
    fprintf(stderr, "Usage: %s <command> [args]\n", progname);
    fprintf(stderr, "\nCommands:\n");
    fprintf(stderr, "  get-hostname          Get system hostname\n");
    fprintf(stderr, "  set-hostname <name>   Set system hostname\n");
    fprintf(stderr, "  ssh-status            Check SSH daemon status\n");
    fprintf(stderr, "  ssh-installed         Check if SSH daemon is installed\n");
    fprintf(stderr, "  ssh-start             Start SSH daemon\n");
    fprintf(stderr, "  ssh-stop              Stop SSH daemon\n");
    fprintf(stderr, "  x11-status            Check if sshd allows X11 forwarding\n");
    fprintf(stderr, "  x11-installed         Check if sshd and xauth are installed\n");
    fprintf(stderr, "  x11-start             Allow X11 forwarding in sshd_config\n");
    fprintf(stderr, "  x11-stop              Disallow X11 forwarding in sshd_config\n");
    fprintf(stderr, "  sftp-status           Check SFTP status\n");
    fprintf(stderr, "  sftp-installed        Check if SFTP subsystem is installed\n");
    fprintf(stderr, "  sftp-start            Start SFTP (enables SSH)\n");
    fprintf(stderr, "  sftp-stop             Stop SFTP announcement\n");
    fprintf(stderr, "  publishd-kick         Make publishd announce changed services now\n");
    fprintf(stderr, "  apply-defaults        Turn on SSH and SFTP once, at the first install\n");
    fprintf(stderr, "  afp-status            Check AFP server status\n");
    fprintf(stderr, "  afp-installed         Check if AFP server (Netatalk) is installed\n");
    fprintf(stderr, "  afp-start             Start AFP server (Netatalk)\n");
    fprintf(stderr, "  afp-stop              Stop AFP server\n");
    fprintf(stderr, "  smb-status            Check Samba server status\n");
    fprintf(stderr, "  smb-installed         Check if Samba server is installed\n");
    fprintf(stderr, "  smb-start             Start Samba server\n");
    fprintf(stderr, "  smb-stop              Stop Samba server\n");
    fprintf(stderr, "  vnc-status            Check VNC server status\n");
    fprintf(stderr, "  vnc-installed         Check if VNC server is installed\n");
    fprintf(stderr, "  vnc-start             Start VNC server\n");
    fprintf(stderr, "  vnc-stop              Stop VNC server\n");
    fprintf(stderr, "  web-status            Check Web Server (nginx) status\n");
    fprintf(stderr, "  web-installed         Check if nginx is installed\n");
    fprintf(stderr, "  web-start             Start Web Server (nginx)\n");
    fprintf(stderr, "  web-stop              Stop Web Server (nginx)\n");
    fprintf(stderr, "  media-status          Check Media Sharing (MiniDLNA) status\n");
    fprintf(stderr, "  media-installed       Check if MiniDLNA is installed\n");
    fprintf(stderr, "  media-start           Start Media Sharing (MiniDLNA)\n");
    fprintf(stderr, "  media-stop            Stop Media Sharing (MiniDLNA)\n");
    fprintf(stderr, "  rdp-status            Check Remote Desktop (xrdp) status\n");
    fprintf(stderr, "  rdp-installed         Check if xrdp is installed\n");
    fprintf(stderr, "  rdp-start             Start Remote Desktop (xrdp)\n");
    fprintf(stderr, "  rdp-stop              Stop Remote Desktop (xrdp)\n");
    exit(1);
}

int main(int argc, char *argv[])
{
    openlog("sharing-helper", LOG_PID | LOG_CONS, LOG_USER);
    
    if (argc < 2) {
        usage(argv[0]);
    }
    
    const char *cmd = argv[1];
    
    /* Commands that don't require root */
    if (strcmp(cmd, "get-hostname") == 0) {
        cmd_get_hostname();
    } else if (strcmp(cmd, "ssh-status") == 0) {
        cmd_ssh_status();
    } else if (strcmp(cmd, "ssh-installed") == 0) {
        cmd_ssh_installed();
    } else if (strcmp(cmd, "x11-status") == 0) {
        cmd_x11_status();
    } else if (strcmp(cmd, "x11-installed") == 0) {
        cmd_x11_installed();
    } else if (strcmp(cmd, "sftp-status") == 0) {
        cmd_sftp_status();
    } else if (strcmp(cmd, "sftp-installed") == 0) {
        cmd_sftp_installed();
    } else if (strcmp(cmd, "afp-status") == 0) {
        cmd_shared_status(&afp_shared);
    } else if (strcmp(cmd, "afp-installed") == 0) {
        cmd_shared_installed(&afp_shared);
    } else if (strcmp(cmd, "smb-status") == 0) {
        cmd_shared_status(&smb_shared);
    } else if (strcmp(cmd, "smb-installed") == 0) {
        cmd_shared_installed(&smb_shared);
    } else if (strcmp(cmd, "vnc-status") == 0) {
        cmd_vnc_status();
    } else if (strcmp(cmd, "vnc-installed") == 0) {
        cmd_vnc_installed();
    } else if (strcmp(cmd, "web-status") == 0) {
        cmd_shared_status(&web_shared);
    } else if (strcmp(cmd, "web-installed") == 0) {
        cmd_shared_installed(&web_shared);
    } else if (strcmp(cmd, "media-status") == 0) {
        cmd_shared_status(&media_shared);
    } else if (strcmp(cmd, "media-installed") == 0) {
        cmd_shared_installed(&media_shared);
    } else if (strcmp(cmd, "rdp-status") == 0) {
        cmd_shared_status(&rdp_shared);
    } else if (strcmp(cmd, "rdp-installed") == 0) {
        cmd_shared_installed(&rdp_shared);
    }
    
    /* Commands that require root */
    if (geteuid() != 0) {
        fprintf(stderr, "Error: This operation requires root privileges\n");
        fprintf(stderr, "Please run with sudo: sudo %s %s\n", argv[0], cmd);
        syslog(LOG_ERR, "sharing-helper: Attempted privileged operation without root: %s", cmd);
        exit(1);
    }
    
    if (strcmp(cmd, "set-hostname") == 0) {
        if (argc < 3) {
            fprintf(stderr, "Error: set-hostname requires a hostname argument\n");
            exit(1);
        }
        cmd_set_hostname(argv[2]);
    } else if (strcmp(cmd, "ssh-start") == 0) {
        cmd_ssh_start();
    } else if (strcmp(cmd, "ssh-stop") == 0) {
        cmd_ssh_stop();
    } else if (strcmp(cmd, "x11-start") == 0) {
        cmd_x11_set(1);
    } else if (strcmp(cmd, "x11-stop") == 0) {
        cmd_x11_set(0);
    } else if (strcmp(cmd, "sftp-start") == 0) {
        cmd_sftp_start();
    } else if (strcmp(cmd, "sftp-stop") == 0) {
        cmd_sftp_stop();
    } else if (strcmp(cmd, "publishd-kick") == 0) {
        cmd_publishd_kick();
    } else if (strcmp(cmd, "apply-defaults") == 0) {
        cmd_apply_defaults();
    } else if (strcmp(cmd, "afp-start") == 0) {
        cmd_shared_start(&afp_shared);
    } else if (strcmp(cmd, "afp-stop") == 0) {
        cmd_shared_stop(&afp_shared);
    } else if (strcmp(cmd, "smb-start") == 0) {
        cmd_shared_start(&smb_shared);
    } else if (strcmp(cmd, "smb-stop") == 0) {
        cmd_shared_stop(&smb_shared);
    } else if (strcmp(cmd, "vnc-start") == 0) {
        cmd_vnc_start();
    } else if (strcmp(cmd, "vnc-stop") == 0) {
        cmd_vnc_stop();
    } else if (strcmp(cmd, "web-start") == 0) {
        cmd_shared_start(&web_shared);
    } else if (strcmp(cmd, "web-stop") == 0) {
        cmd_shared_stop(&web_shared);
    } else if (strcmp(cmd, "media-start") == 0) {
        cmd_shared_start(&media_shared);
    } else if (strcmp(cmd, "media-stop") == 0) {
        cmd_shared_stop(&media_shared);
    } else if (strcmp(cmd, "rdp-start") == 0) {
        cmd_shared_start(&rdp_shared);
    } else if (strcmp(cmd, "rdp-stop") == 0) {
        cmd_shared_stop(&rdp_shared);
    } else {
        fprintf(stderr, "Error: Unknown command: %s\n", cmd);
        usage(argv[0]);
    }
    
    closelog();
    return 0;
}
