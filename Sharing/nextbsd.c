/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#include <unistd.h>
#include <sys/stat.h>
#include <errno.h>
#include "nextbsd.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

int nextbsd_is_sysname(const char *sysname)
{
    return sysname != NULL && strcmp(sysname, "NextBSD") == 0;
}

/* Length of s without trailing whitespace. */
static size_t trimmed_length(const char *s)
{
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) {
        len--;
    }
    return len;
}

computer_name_result computer_name_parse_scutil_get(const char *key,
                                                    const char *output,
                                                    int exit_status,
                                                    char *name,
                                                    size_t size)
{
    size_t len = trimmed_length(output);

    if (size > 0) {
        name[0] = '\0';
    }

    if (exit_status != 0) {
        /* scutil fails with "<key>: not set" for a name nobody chose, which
         * is a valid state and not an error. */
        char not_set[128];
        int n = snprintf(not_set, sizeof(not_set), "%s: not set", key);
        if (n > 0 && (size_t)n == len && strncmp(output, not_set, len) == 0) {
            return COMPUTER_NAME_NOT_SET;
        }
        return COMPUTER_NAME_ERROR;
    }

    if (len == 0 || len >= size || strchr(output, ':') != NULL) {
        return COMPUTER_NAME_ERROR;
    }
    memcpy(name, output, len);
    name[len] = '\0';
    return COMPUTER_NAME_SET;
}

/* Appends s with the XML special characters escaped; -1 when it does not fit. */
static int append_escaped(char *buf, size_t size, size_t *len, const char *s)
{
    for (; *s != '\0'; s++) {
        const char *piece;
        char one[2] = { *s, '\0' };

        switch (*s) {
        case '&': piece = "&amp;"; break;
        case '<': piece = "&lt;"; break;
        case '>': piece = "&gt;"; break;
        default: piece = one; break;
        }
        size_t n = strlen(piece);
        if (*len + n >= size) {
            return -1;
        }
        memcpy(buf + *len, piece, n);
        *len += n;
    }
    buf[*len] = '\0';
    return 0;
}

int nextbsd_service_plist(const char *name, const char *type, int port,
                          char *buf, size_t size)
{
    size_t len = 0;
    int n;

    if (name[0] == '\0' || port < 1 || port > 65535 || size == 0) {
        return -1;
    }
    n = snprintf(buf, size,
                 "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
                 "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
                 "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
                 "<plist version=\"1.0\">\n"
                 "<dict>\n"
                 "\t<key>Name</key>\n"
                 "\t<string>");
    if (n < 0 || (size_t)n >= size) {
        return -1;
    }
    len = (size_t)n;
    if (append_escaped(buf, size, &len, name) != 0) {
        return -1;
    }
    n = snprintf(buf + len, size - len,
                 "</string>\n"
                 "\t<key>Type</key>\n"
                 "\t<string>");
    if (n < 0 || (size_t)n >= size - len) {
        return -1;
    }
    len += (size_t)n;
    if (append_escaped(buf, size, &len, type) != 0) {
        return -1;
    }
    n = snprintf(buf + len, size - len,
                 "</string>\n"
                 "\t<key>Port</key>\n"
                 "\t<integer>%d</integer>\n"
                 "</dict>\n"
                 "</plist>\n", port);
    if (n < 0 || (size_t)n >= size - len) {
        return -1;
    }
    return 0;
}

static void service_path(char *path, size_t size, const char *dir,
                         const char *prefix, const char *service, const char *suffix)
{
    snprintf(path, size, "%s/%sio.github.gershwin-desktop.sharing.%s.plist%s",
             dir, prefix, service, suffix);
}

static int make_dir(const char *path)
{
    if (mkdir(path, 0755) != 0 && errno != EEXIST) {
        perror(path);
        return -1;
    }
    return 0;
}

static int file_holds(const char *path, const char *text)
{
    char old[2048];
    FILE *f = fopen(path, "r");

    if (f == NULL) {
        return 0;
    }
    size_t n = fread(old, 1, sizeof(old) - 1, f);
    old[n] = '\0';
    fclose(f);
    return strcmp(old, text) == 0;
}

/* Written beside the target and renamed over it, because mDNSResponder watches
 * the directory and must never read half a file; it skips names starting with
 * a dot, so the temporary file is never advertised. */
int nextbsd_publish(const char *dir, const char *service, const char *name,
                    const char *type, int port)
{
    char plist[2048];
    char parent[512];
    char path[512];
    char tmp[512];
    char *slash;
    FILE *f;

    if (nextbsd_service_plist(name, type, port, plist, sizeof(plist)) != 0) {
        fprintf(stderr, "Cannot advertise %s on port %d\n", type, port);
        return -1;
    }
    service_path(path, sizeof(path), dir, "", service, "");
    if (file_holds(path, plist)) {
        return 0;
    }
    snprintf(parent, sizeof(parent), "%s", dir);
    slash = strrchr(parent, '/');
    if (slash != NULL && slash != parent) {
        *slash = '\0';
        if (make_dir(parent) != 0) {
            return -1;
        }
    }
    if (make_dir(dir) != 0) {
        return -1;
    }
    service_path(tmp, sizeof(tmp), dir, ".", service, ".tmp");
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

int nextbsd_unpublish(const char *dir, const char *service)
{
    char path[512];

    service_path(path, sizeof(path), dir, "", service, "");
    if (unlink(path) != 0 && errno != ENOENT) {
        perror(path);
        return -1;
    }
    return 0;
}

int nextbsd_is_published(const char *dir, const char *service)
{
    char path[512];

    service_path(path, sizeof(path), dir, "", service, "");
    return access(path, F_OK) == 0;
}

nextbsd_publication_kind nextbsd_publication(const char *service)
{
    if (strcmp(service, "ssh") == 0) {
        return PUBLICATION_BY_SSHD;
    }
    if (strcmp(service, "sftp") == 0) {
        return PUBLICATION_RENAME_ONLY;
    }
    return PUBLICATION_FOLLOWS_SERVICE;
}
