/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "network-helper-bsd.h"

#if defined(__OpenBSD__) || defined(__NetBSD__)

#include "NetworkHelperValidation.h"
#include "bsd-wlan.h"

#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#if defined(__OpenBSD__)
#include <util.h>
#endif

#define IFCONFIG "/sbin/ifconfig"

/* Seconds to wait for the network to accept the password, and for its DHCP
 * server after that. */
#define JOIN_WAIT 25
#define ADDRESS_WAIT 25

/* Runs args[0] with exactly these arguments, no shell.  Its output goes to
 * out when that is not NULL and is dropped otherwise; its errors are shown
 * when show_errors is set. */
static int run(char *const args[], char *out, size_t out_size, int show_errors)
{
    int fds[2] = { -1, -1 };
    int status;
    pid_t pid;

    if (out != NULL) {
        out[0] = '\0';
        if (pipe(fds) != 0) {
            return 1;
        }
    }
    pid = fork();
    if (pid < 0) {
        if (out != NULL) {
            close(fds[0]);
            close(fds[1]);
        }
        return 1;
    }
    if (pid == 0) {
        int null_fd = open("/dev/null", O_RDWR);
        if (null_fd >= 0) {
            dup2(null_fd, STDIN_FILENO);
            dup2(out != NULL ? fds[1] : null_fd, STDOUT_FILENO);
            if (!show_errors) {
                dup2(null_fd, STDERR_FILENO);
            }
            if (null_fd > STDERR_FILENO) {
                close(null_fd);
            }
        }
        if (out != NULL) {
            close(fds[0]);
            if (fds[1] > STDERR_FILENO) {
                close(fds[1]);
            }
        }
        setenv("LC_ALL", "C", 1);
        execv(args[0], args);
        _exit(127);
    }
    if (out != NULL) {
        size_t used = 0;
        char rest[256];
        ssize_t n;
        close(fds[1]);
        /* Read to the end: a full pipe would hold the program up. */
        for (;;) {
            if (used + 1 < out_size) {
                n = read(fds[0], out + used, out_size - 1 - used);
            } else {
                n = read(fds[0], rest, sizeof(rest));
            }
            if (n < 0 && errno == EINTR) {
                continue;
            }
            if (n <= 0) {
                break;
            }
            if (used + 1 < out_size) {
                used += (size_t)n;
            }
        }
        out[used] = '\0';
        close(fds[0]);
    }
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) {
            return 1;
        }
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}

#define RUN(...) run((char *[]){ __VA_ARGS__, NULL }, NULL, 0, 1)
#define RUN_SILENT(...) run((char *[]){ __VA_ARGS__, NULL }, NULL, 0, 0)

static int find_wlan(char *device, size_t size)
{
    if (bw_first_device(device, size)) {
        return 1;
    }
    fprintf(stderr, "No WLAN device found\n");
    return 0;
}

static int is_joined_to(const char *device, const char *ssid)
{
    struct bw_status status;
    return bw_get_status(device, &status) && status.joined
        && status.ssid_len == strlen(ssid)
        && memcmp(status.ssid, ssid, status.ssid_len) == 0;
}

/* Replaces a file of the system's configuration in one step. */
static int write_file(const char *path, const char *text, mode_t mode)
{
    char temporary[PATH_MAX];
    size_t length = strlen(text);
    int fd;

    snprintf(temporary, sizeof(temporary), "%s.XXXXXXXX", path);
    fd = mkstemp(temporary);
    if (fd < 0) {
        fprintf(stderr, "Could not write %s: %s\n", path, strerror(errno));
        return 0;
    }
    /* root:wheel */
    if (write(fd, text, length) != (ssize_t)length || fchown(fd, 0, 0) != 0
        || fchmod(fd, mode) != 0 || fsync(fd) != 0 || close(fd) != 0
        || rename(temporary, path) != 0) {
        fprintf(stderr, "Could not write %s: %s\n", path, strerror(errno));
        unlink(temporary);
        return 0;
    }
    return 1;
}

/* The text of a file; NULL when it cannot be read. */
static char *read_file(const char *path)
{
    struct stat info;
    char *text;
    ssize_t n;
    int fd = open(path, O_RDONLY);

    if (fd < 0) {
        return NULL;
    }
    if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size > 1024 * 1024
        || (text = malloc((size_t)info.st_size + 1)) == NULL) {
        close(fd);
        return NULL;
    }
    n = read(fd, text, (size_t)info.st_size);
    close(fd);
    text[n > 0 ? n : 0] = '\0';
    return text;
}

static int wait_for_address(const char *device)
{
    int i;
    for (i = 0; i < ADDRESS_WAIT * 2; i++) {
        if (bw_has_ipv4(device)) {
            return 1;
        }
        usleep(500000);
    }
    return 0;
}

#if defined(__OpenBSD__)

/* ===== OpenBSD ===== */

static void hostname_path(const char *device, char *path, size_t size)
{
    snprintf(path, size, "/etc/hostname.%s", device);
}

/* Writes the networks to join at boot: hostname.if(5) without the join line
 * of this network, followed by its new one (NULL for none).  netstart(8)
 * runs these lines through a shell, so the name and the key are only ever
 * written as hexadecimal digits. */
static int store_join(const char *device, const char *ssid_hex, const char *line)
{
    char path[64];
    char prefix[2 * BW_SSID_MAX + 16];
    char *old, *text, *cursor, *next;
    size_t size;
    int ok;

    hostname_path(device, path, sizeof(path));
    snprintf(prefix, sizeof(prefix), "join 0x%s", ssid_hex);
    old = read_file(path);
    if (old == NULL && line == NULL) {
        return 1;
    }
    size = (old != NULL ? strlen(old) : 0) + (line != NULL ? strlen(line) : 0) + 64;
    text = calloc(1, size);
    if (text == NULL) {
        free(old);
        return 0;
    }
    if (old == NULL) {
        strlcpy(text, "inet autoconf\ninet6 autoconf\n", size);
    }
    for (cursor = old; cursor != NULL && *cursor != '\0'; cursor = next) {
        size_t length = strcspn(cursor, "\n");
        size_t skip = strlen(prefix);
        next = cursor + length + (cursor[length] == '\n');
        if (strncmp(cursor, prefix, skip) == 0
            && (cursor[skip] == ' ' || cursor[skip] == '\n' || cursor[skip] == '\0')) {
            continue;
        }
        cursor[length] = '\0';
        strlcat(text, cursor, size);
        strlcat(text, "\n", size);
    }
    if (line != NULL) {
        strlcat(text, line, size);
        strlcat(text, "\n", size);
    }
    ok = write_file(path, text, 0640);
    free(text);
    free(old);
    return ok;
}

/* The key of a WPA network as ifconfig takes it: the 256 bits, computed here
 * so that ifconfig and the file never see the password itself. */
static int wpa_key(const char *ssid, const char *password, char *out, size_t size)
{
    uint8_t key[32];
    char quoted[80];
    size_t i;

    if (!nh_psk_argument(password, quoted, sizeof(quoted)) || size < 2 + 64 + 1) {
        return 0;
    }
    strlcpy(out, "0x", size);
    if (quoted[0] != '"') {
        strlcat(out, quoted, size);         /* already the 64 digits */
        return 1;
    }
    if (pkcs5_pbkdf2(password, strlen(password), (const uint8_t *)ssid, strlen(ssid),
                     key, sizeof(key), 4096) != 0) {
        return 0;
    }
    for (i = 0; i < sizeof(key); i++) {
        snprintf(out + 2 + 2 * i, size - 2 - 2 * i, "%02x", key[i]);
    }
    explicit_bzero(key, sizeof(key));
    return 1;
}

/* Leaves the network, and the ones to join by itself with it: the kernel
 * would join the next of them at once. */
static int wlan_leave(const char *device)
{
    int result;
    RUN_SILENT(IFCONFIG, (char *)device, "-joinlist");
    result = RUN(IFCONFIG, (char *)device, "-nwid");
    return result;
}

static int get_address(const char *device)
{
    char interface_file[64];
    hostname_path(device, interface_file, sizeof(interface_file));
    if (access(interface_file, F_OK) != 0) {
        RUN(IFCONFIG, (char *)device, "inet", "autoconf");
        RUN(IFCONFIG, (char *)device, "inet6", "autoconf");
    }
    return RUN_SILENT("/usr/sbin/dhcpleasectl", "-w", "10", (char *)device);
}

static int wlan_connect(const char *device, const char *ssid, const char *password)
{
    char ssid_hex[2 * BW_SSID_MAX + 1];
    char name[2 * BW_SSID_MAX + 3];
    char key[80] = "";
    char line[256];
    int with_key = password != NULL && password[0] != '\0';
    int i, result;

    if (!nh_ssid_hex(ssid, ssid_hex, sizeof(ssid_hex))) {
        fprintf(stderr, "The network name must be 1 to 32 bytes long\n");
        return 1;
    }
    if (with_key && !wpa_key(ssid, password, key, sizeof(key))) {
        fprintf(stderr, "The password must be 8 to 63 characters long\n");
        return 1;
    }
    snprintf(name, sizeof(name), "0x%s", ssid_hex);

    /* nwid, not join: of several known networks join takes the strongest,
       not the one that was chosen. */
    wlan_leave(device);
    result = with_key
        ? RUN(IFCONFIG, (char *)device, "nwid", name, "wpakey", key, "up")
        : RUN(IFCONFIG, (char *)device, "nwid", name, "up");
    if (result != 0) {
        wlan_leave(device);
        return result;
    }
    for (i = 0; i < JOIN_WAIT * 2 && !is_joined_to(device, ssid); i++) {
        usleep(500000);
    }
    if (!is_joined_to(device, ssid)) {
        wlan_leave(device);
        fprintf(stderr, with_key
                ? "Could not join '%s'. Check the password and the distance to the network.\n"
                : "Could not join '%s'.\n", ssid);
        return 1;
    }
    snprintf(line, sizeof(line), with_key ? "join %s wpakey %s" : "join %s", name, key);
    store_join(device, ssid_hex, line);
    get_address(device);
    if (!wait_for_address(device)) {
        fprintf(stderr, "Joined '%s', but the network gave no IP address.\n", ssid);
        return 1;
    }
    return 0;
}

static int connection_delete(const char *device, const char *ssid)
{
    char ssid_hex[2 * BW_SSID_MAX + 1];
    if (!nh_ssid_hex(ssid, ssid_hex, sizeof(ssid_hex))) {
        fprintf(stderr, "The network name must be 1 to 32 bytes long\n");
        return 1;
    }
    if (is_joined_to(device, ssid)) {
        wlan_leave(device);
    } else {
        char name[2 * BW_SSID_MAX + 3];
        snprintf(name, sizeof(name), "0x%s", ssid_hex);
        RUN_SILENT(IFCONFIG, (char *)device, "-join", name);
    }
    return store_join(device, ssid_hex, NULL) ? 0 : 1;
}

static int interface_enable(const char *device)
{
    char path[64];
    hostname_path(device, path, sizeof(path));
    if (access(path, F_OK) == 0) {
        /* The configuration of this interface, whatever it is. */
        int result = RUN("/bin/sh", "/etc/netstart", (char *)device);
        if (result != 0) {
            return result;
        }
        return RUN(IFCONFIG, (char *)device, "up");
    }
    if (RUN(IFCONFIG, (char *)device, "up") != 0) {
        return 1;
    }
    get_address(device);
    return 0;
}

static int dhcp_renew(const char *device)
{
    get_address(device);
    if (!wait_for_address(device)) {
        fprintf(stderr, "No DHCP server gave %s an IP address.\n", device);
        return 1;
    }
    return 0;
}

static int dhcp_release(const char *device)
{
    return RUN(IFCONFIG, (char *)device, "inet", "-autoconf");
}

static int wlan_enable(const char *device)
{
    return RUN(IFCONFIG, (char *)device, "up");
}

/* The kernel keeps looking while no network is joined. */
static int wlan_scan(const char *device)
{
    struct bw_status status;
    if (!bw_get_status(device, &status) || !status.up) {
        return 1;
    }
    if (status.joined && bw_request_scan(device)) {
        sleep(3);
    }
    return 0;
}

#else

/* ===== NetBSD ===== */

#define WPA_CLI "/usr/sbin/wpa_cli"
#define WPA_SUPPLICANT "/usr/sbin/wpa_supplicant"
#define WPA_SOCKETS "/var/run/wpa_supplicant"
#define WPA_CONF "/etc/wpa_supplicant.conf"

/* Newer versions of wpa_cli begin their answer with the time of day,
 * "12:32:37.315: OK". */
static void drop_time(char *reply)
{
    int hour, minute, second, fraction, length = 0;
    if (sscanf(reply, "%2d:%2d:%2d.%d: %n", &hour, &minute, &second, &fraction, &length) == 4
        && length > 0) {
        memmove(reply, reply + length, strlen(reply + length) + 1);
    }
}

static int ask_supplicant(char *const args[], char *reply, size_t size)
{
    int result = run(args, reply, size, 0);
    drop_time(reply);
    return result;
}

#define WPA(...) ask_supplicant((char *[]){ WPA_CLI, "-p", WPA_SOCKETS, "-i", (char *)device, \
                                            __VA_ARGS__, NULL }, reply, sizeof(reply))

/* One wpa_cli command that answers OK. */
#define WPA_OK(...) (WPA(__VA_ARGS__) == 0 && strncmp(reply, "OK", 2) == 0)

static int supplicant_runs(const char *device)
{
    char reply[256];
    return WPA("ping") == 0 && strstr(reply, "PONG") != NULL;
}

/* Starts wpa_supplicant for the card at boot as well, unless rc.conf already
 * says something about it. */
static void start_supplicant_at_boot(const char *device)
{
    static const char path[] = "/etc/rc.conf.d/wpa_supplicant";
    char *conf = read_file("/etc/rc.conf");
    char *line = conf;
    char text[256];

    while (line != NULL && *line != '\0') {
        if (strncmp(line, "wpa_supplicant=", 15) == 0) {
            free(conf);
            return;
        }
        line = strchr(line, '\n');
        line = line != NULL ? line + 1 : NULL;
    }
    free(conf);
    if (access(path, F_OK) == 0) {
        return;
    }
    mkdir("/etc/rc.conf.d", 0755);
    snprintf(text, sizeof(text), "# Written by the Network preference pane\n"
             "wpa_supplicant=YES\nwpa_supplicant_flags=\"-i %s -c " WPA_CONF "\"\n", device);
    write_file(path, text, 0644);
}

/* Its file holds passwords, and it writes it anew readable for all. */
static int save_networks(const char *device)
{
    char reply[256];
    int saved = WPA_OK("save_config");
    chmod(WPA_CONF, 0640);
    return saved;
}

static int start_supplicant(const char *device)
{
    int i;

    if (supplicant_runs(device)) {
        return 1;
    }
    if (access(WPA_CONF, F_OK) != 0
        && !write_file(WPA_CONF, "ctrl_interface=" WPA_SOCKETS "\n"
                       "ctrl_interface_group=wheel\nupdate_config=1\n", 0640)) {
        return 0;
    }
    mkdir(WPA_SOCKETS, 0755);
    if (RUN(WPA_SUPPLICANT, "-B", "-i", (char *)device, "-c", WPA_CONF) != 0) {
        fprintf(stderr, "wpa_supplicant did not start for %s\n", device);
        return 0;
    }
    for (i = 0; i < 20; i++) {
        if (supplicant_runs(device)) {
            return 1;
        }
        usleep(250000);
    }
    fprintf(stderr, "wpa_supplicant runs but cannot be controlled: "
            WPA_CONF " needs a ctrl_interface line\n");
    return 0;
}

/* Removes the networks with this name from wpa_supplicant's list, except
 * the one with the id keep (-1: none is kept).  How many went. */
static int remove_networks(const char *device, const char *ssid, int keep)
{
    char list[8192];
    char reply[256];
    char hex[2 * BW_SSID_MAX + 1];
    char quoted[BW_SSID_MAX + 3];
    char *line, *last = NULL;
    int removed = 0;

    if (!nh_ssid_hex(ssid, hex, sizeof(hex))
        || ask_supplicant((char *[]){ WPA_CLI, "-p", WPA_SOCKETS, "-i", (char *)device,
                                      "list_networks", NULL }, list, sizeof(list)) != 0) {
        return 0;
    }
    snprintf(quoted, sizeof(quoted), "\"%s\"", ssid);
    for (line = strtok_r(list, "\n", &last); line != NULL; line = strtok_r(NULL, "\n", &last)) {
        char id[16];
        char *end;
        long number = strtol(line, &end, 10);
        if (end == line || *end != '\t' || number < 0 || number > INT_MAX || number == keep) {
            continue;
        }
        snprintf(id, sizeof(id), "%ld", number);
        /* The list escapes names; asked for one, it is quoted text or hex. */
        if (WPA("get_network", id, "ssid") != 0) {
            continue;
        }
        reply[strcspn(reply, "\n")] = '\0';
        if ((strcmp(reply, quoted) == 0 || strcasecmp(reply, hex) == 0)
            && WPA_OK("remove_network", id)) {
            removed++;
        }
    }
    return removed;
}

static int wlan_leave(const char *device)
{
    char reply[256];
    /* Without wpa_supplicant the kernel joins open networks by itself. */
    if (!start_supplicant(device)) {
        return 1;
    }
    return WPA_OK("disconnect") ? 0 : 1;
}

static int get_address(const char *device)
{
    /* The running dhcpcd (all interfaces) starts over on this one; without
       one, a dhcpcd of its own. */
    if (RUN_SILENT("/sbin/dhcpcd", "-n", (char *)device) == 0) {
        return 0;
    }
    return RUN_SILENT("/sbin/dhcpcd", "-q", "-b", (char *)device);
}

static int wlan_connect(const char *device, const char *ssid, const char *password)
{
    char reply[4096];
    char ssid_hex[2 * BW_SSID_MAX + 1];
    char key[80];
    char id[16];
    int with_key = password != NULL && password[0] != '\0';
    int i, number, configured, joined = 0;

    if (!nh_ssid_hex(ssid, ssid_hex, sizeof(ssid_hex))) {
        fprintf(stderr, "The network name must be 1 to 32 bytes long\n");
        return 1;
    }
    if (with_key && !nh_psk_argument(password, key, sizeof(key))) {
        fprintf(stderr, "The password must be 8 to 63 characters long\n");
        return 1;
    }
    if (RUN(IFCONFIG, (char *)device, "up") != 0 || !start_supplicant(device)) {
        return 1;
    }
    if (WPA("add_network") != 0 || reply[0] < '0' || reply[0] > '9') {
        fprintf(stderr, "wpa_supplicant did not take the network\n");
        return 1;
    }
    number = atoi(reply);
    snprintf(id, sizeof(id), "%d", number);
    configured = WPA_OK("set_network", id, "ssid", ssid_hex)
        /* Finds a network that hides its name, too. */
        && WPA_OK("set_network", id, "scan_ssid", "1")
        && (with_key ? WPA_OK("set_network", id, "psk", key)
                     : WPA_OK("set_network", id, "key_mgmt", "NONE"))
        && WPA_OK("select_network", id);
    for (i = 0; configured && i < JOIN_WAIT * 2 && !joined; i++) {
        usleep(500000);
        joined = WPA("status") == 0 && strstr(reply, "wpa_state=COMPLETED") != NULL
            && is_joined_to(device, ssid);
    }
    if (!joined) {
        WPA("remove_network", id);
        WPA("disconnect");
        fprintf(stderr, with_key
                ? "Could not join '%s'. Check the password and the distance to the network.\n"
                : "Could not join '%s'.\n", ssid);
        return 1;
    }
    remove_networks(device, ssid, number);
    if (save_networks(device)) {
        start_supplicant_at_boot(device);
    } else {
        fprintf(stderr, "The network was not saved: " WPA_CONF " needs update_config=1\n");
    }
    get_address(device);
    if (!wait_for_address(device)) {
        fprintf(stderr, "Joined '%s', but the network gave no IP address.\n", ssid);
        return 1;
    }
    return 0;
}

static int connection_delete(const char *device, const char *ssid)
{
    if (!start_supplicant(device)) {
        return 1;
    }
    if (remove_networks(device, ssid, -1) == 0) {
        fprintf(stderr, "The network '%s' is not saved\n", ssid);
        return 1;
    }
    return save_networks(device) ? 0 : 1;
}

static int interface_enable(const char *device)
{
    if (RUN(IFCONFIG, (char *)device, "up") != 0) {
        return 1;
    }
    get_address(device);
    return 0;
}

static int dhcp_renew(const char *device)
{
    get_address(device);
    if (!wait_for_address(device)) {
        fprintf(stderr, "No DHCP server gave %s an IP address.\n", device);
        return 1;
    }
    return 0;
}

static int dhcp_release(const char *device)
{
    return RUN("/sbin/dhcpcd", "-k", (char *)device);
}

static int wlan_enable(const char *device)
{
    return RUN(IFCONFIG, (char *)device, "up");
}

/* Only while no network is joined: a scan would end the connection. */
static int wlan_scan(const char *device)
{
    struct bw_status status;
    if (!bw_get_status(device, &status) || !status.up) {
        return 1;
    }
    if (!status.joined && bw_request_scan(device)) {
        sleep(3);
    }
    return 0;
}

#endif

/* ===== Both ===== */

static const char *interface_argument(int argc, char *argv[])
{
    if (argc < 3 || !nh_is_interface_name(argv[2])) {
        fprintf(stderr, "Error: %s needs the name of a network interface\n", argv[1]);
        return NULL;
    }
    return argv[2];
}

int native_bsd_command(int argc, char *argv[])
{
    const char *command = argv[1];
    char wlan[BW_NAME_SIZE];
    const char *device;

    if (strncmp(command, "wlan-", 5) == 0 || strcmp(command, "connection-delete") == 0) {
        if (strcmp(command, "wlan-direct-connect") == 0) {
            if ((device = interface_argument(argc, argv)) == NULL) {
                return 1;
            }
            strlcpy(wlan, device, sizeof(wlan));
            argc--, argv++;
            command = "wlan-connect";
        } else if (!find_wlan(wlan, sizeof(wlan))) {
            return 1;
        }
        if (strcmp(command, "wlan-enable") == 0) {
            return wlan_enable(wlan);
        }
        if (strcmp(command, "wlan-disable") == 0) {
            return RUN(IFCONFIG, wlan, "down");
        }
        if (strcmp(command, "wlan-disconnect") == 0) {
            return wlan_leave(wlan);
        }
        if (strcmp(command, "wlan-scan") == 0) {
            return wlan_scan(wlan);
        }
        if (argc >= 3 && strcmp(command, "wlan-connect") == 0) {
            return wlan_connect(wlan, argv[2], argc >= 4 ? argv[3] : NULL);
        }
        if (argc >= 3 && strcmp(command, "connection-delete") == 0) {
            return connection_delete(wlan, argv[2]);
        }
    } else if (strcmp(command, "interface-enable") == 0 || strcmp(command, "connection-up") == 0) {
        device = interface_argument(argc, argv);
        return device != NULL ? interface_enable(device) : 1;
    } else if (strcmp(command, "interface-disable") == 0
               || strcmp(command, "connection-down") == 0) {
        device = interface_argument(argc, argv);
        return device != NULL ? RUN(IFCONFIG, (char *)device, "down") : 1;
    } else if (strcmp(command, "dhcp-renew") == 0) {
        device = interface_argument(argc, argv);
        return device != NULL ? dhcp_renew(device) : 1;
    } else if (strcmp(command, "dhcp-release") == 0) {
        device = interface_argument(argc, argv);
        return device != NULL ? dhcp_release(device) : 1;
    }
    fprintf(stderr, "Error: '%s' is not supported on this system, or needs more arguments\n",
            command);
    return 1;
}

#else

int native_bsd_command(int argc, char *argv[])
{
    (void)argc;
    (void)argv;
    return 1;
}

#endif
