/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#include "LWConsoleSession.h"

#include <sys/stat.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#if defined(__FreeBSD__)
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/user.h>
#endif

const char *const LWConsoleSessionDirectory = "/var/run/loginwindow";

int LWConsoleSessionFormat(char *buf, size_t size, const char *bootID,
                           const char *user, unsigned long uid, long sid,
                           long long leaderStart)
{
    if (user[0] == '\0' || strpbrk(user, " \t\n") != NULL) {
        return -1;
    }
    int n = snprintf(buf, size,
                     "boot %s\nuser %s\nuid %lu\nsid %ld\npid %ld %lld\n",
                     bootID, user, uid, sid, sid, leaderStart);
    if (n < 0 || (size_t)n >= size) {
        return -1;
    }
    return n;
}

static int LWConsoleSessionPath(char *path, size_t size, const char *dir,
                                uid_t uid, const char *suffix)
{
    int n = snprintf(path, size, "%s/%lu.session%s", dir,
                     (unsigned long)uid, suffix);
    if (n < 0 || (size_t)n >= size) {
        errno = ENAMETOOLONG;
        return -1;
    }
    return 0;
}

#if defined(__FreeBSD__)

/* kern.boot_id in hex, as SettingsHelper prints it to compare */
static int LWConsoleSessionBootID(char *text, size_t size)
{
    unsigned char id[64];
    size_t length = sizeof(id);

    if (sysctlbyname("kern.boot_id", id, &length, NULL, 0) != 0 || length == 0
        || size < 2 * length + 1) {
        /* a session SettingsHelper could not tell from one of an earlier boot */
        errno = ENOTSUP;
        return -1;
    }
    for (size_t i = 0; i < length; i++) {
        snprintf(text + 2 * i, 3, "%02x", id[i]);
    }
    return 0;
}

/* a process's start, microseconds since boot, as SettingsHelper computes it */
static int LWConsoleSessionStart(pid_t pid, long long *start)
{
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, pid };
    struct kinfo_proc kp;
    struct timeval boot;
    size_t length = sizeof(kp), bootLength = sizeof(boot);

    if (sysctl(mib, 4, &kp, &length, NULL, 0) != 0 || length < sizeof(kp)
        || sysctlbyname("kern.boottime", &boot, &bootLength, NULL, 0) != 0) {
        return -1;
    }
    *start = (long long)(kp.ki_start.tv_sec - boot.tv_sec) * 1000000LL
        + (long long)(kp.ki_start.tv_usec - boot.tv_usec);
    return 0;
}

int LWConsoleSessionWrite(const char *dir, const char *user, uid_t uid,
                          pid_t leader)
{
    char bootID[2 * 64 + 1], text[1024], path[PATH_MAX], temp[PATH_MAX];
    long long start;
    struct stat st;

    if (LWConsoleSessionBootID(bootID, sizeof(bootID)) != 0
        || LWConsoleSessionStart(leader, &start) != 0) {
        return -1;
    }
    int length = LWConsoleSessionFormat(text, sizeof(text), bootID, user,
                                        (unsigned long)uid, (long)leader, start);
    if (length < 0) {
        errno = EINVAL;
        return -1;
    }
    if (mkdir(dir, 0755) != 0 && errno != EEXIST) {
        return -1;
    }
    /* a link or a file someone put there would not be ours to write into */
    if (lstat(dir, &st) != 0) {
        return -1;
    }
    if (!S_ISDIR(st.st_mode)) {
        errno = ENOTDIR;
        return -1;
    }
    if (LWConsoleSessionPath(path, sizeof(path), dir, uid, "") != 0
        || LWConsoleSessionPath(temp, sizeof(temp), dir, uid, ".new") != 0) {
        return -1;
    }
    (void)unlink(temp);
    int fd = open(temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                  0644);
    if (fd < 0) {
        return -1;
    }
    /* the umask must not leave it writable by others, nor make it unreadable */
    if (fchmod(fd, 0644) != 0 || write(fd, text, (size_t)length) != length) {
        int saved = errno;

        close(fd);
        unlink(temp);
        errno = saved;
        return -1;
    }
    close(fd);
    /* SettingsHelper never sees half a record */
    if (rename(temp, path) != 0) {
        int saved = errno;

        unlink(temp);
        errno = saved;
        return -1;
    }
    return 0;
}

#else

int LWConsoleSessionWrite(const char *dir, const char *user, uid_t uid,
                          pid_t leader)
{
    (void)dir;
    (void)user;
    (void)uid;
    (void)leader;
    errno = ENOTSUP;
    return -1;
}

#endif

int LWConsoleSessionRemove(const char *dir, uid_t uid)
{
    char path[PATH_MAX];

    if (LWConsoleSessionPath(path, sizeof(path), dir, uid, "") != 0) {
        return -1;
    }
    if (unlink(path) != 0 && errno != ENOENT) {
        return -1;
    }
    return 0;
}
