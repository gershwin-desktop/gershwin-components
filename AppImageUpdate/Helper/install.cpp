/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The only part of an update that runs as root. The application starts it
   through sudo before the download, so that the password is asked for while
   the user is there, and then talks to it:

     prints "ready"      it may change the folder
     reads LENGTH bytes  the new file
     prints "installed"  the file is in place, a replaced one is .zs-old
     reads "r"           the user does not want the new version
     prints "reverted"   everything is as it was

   The end of the input ends it at any time; a file that did not arrive whole
   is removed. It gets the contents and not a path, so that it never opens a
   file of the user's choice as root. */

#include "install.h"

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <string>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

static int failed(const char *what)
{
    std::fprintf(stderr, "%s: %s\n", what, std::strerror(errno));
    return 1;
}

static void say(const char *word)
{
    std::puts(word);
    std::fflush(stdout);
}

static bool isPlainName(const char *name)
{
    return name[0] != '\0' && std::strchr(name, '/') == nullptr && std::strcmp(name, ".") != 0
        && std::strcmp(name, "..") != 0;
}

/* Copies exactly the given number of bytes from standard input. */
static bool receive(int file, long long length)
{
    std::vector<char> buffer(1 << 16);
    while (length > 0) {
        size_t wanted = length < static_cast<long long>(buffer.size())
            ? static_cast<size_t>(length) : buffer.size();
        ssize_t got = read(STDIN_FILENO, buffer.data(), wanted);
        if (got < 0 && errno == EINTR) {
            continue;
        }
        if (got <= 0) {
            if (got == 0) {
                errno = ECANCELED;
            }
            return false;
        }
        for (ssize_t done = 0; done < got;) {
            ssize_t n = write(file, buffer.data() + done, static_cast<size_t>(got - done));
            if (n < 0 && errno == EINTR) {
                continue;
            }
            if (n < 0) {
                return false;
            }
            done += n;
        }
        length -= got;
    }
    return true;
}

int install(const char *directory, const char *name, const char *previous, long long length,
            unsigned int mode)
{
    if (!isPlainName(name) || (previous[0] != '\0' && !isPlainName(previous)) || length <= 0) {
        std::fputs("bad arguments\n", stderr);
        return 64;
    }
    /* All names below are looked up in this folder, even if its path leads
       elsewhere by then. */
    int folder = open(directory, O_RDONLY | O_DIRECTORY);
    if (folder < 0) {
        return failed(directory);
    }
    if (faccessat(folder, ".", W_OK, AT_EACCESS) != 0) {
        return failed(directory);
    }
    say("ready");

    const std::string part = std::string(name) + ".part-" + std::to_string(getpid());
    int file = openat(folder, part.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (file < 0) {
        return failed(part.c_str());
    }
    bool complete = receive(file, length);
    /* The new file belongs to whom the previous one did. No set-user-ID bit
       is carried over to contents that came from the network. */
    struct stat old;
    if (complete && previous[0] != '\0'
        && fstatat(folder, previous, &old, AT_SYMLINK_NOFOLLOW) == 0 && S_ISREG(old.st_mode)) {
        complete = fchown(file, old.st_uid, old.st_gid) == 0;
    }
    complete = complete && fchmod(file, mode & 0777) == 0;
    /* The contents reach the disk before the name does, so a power cut never
       leaves a file of the right name with missing data. */
    complete = complete && fsync(file) == 0;
    int reason = errno;
    if (close(file) != 0 && complete) {
        reason = errno;
        complete = false;
    }
    if (!complete) {
        unlinkat(folder, part.c_str(), 0);
        errno = reason;
        return failed(name);
    }

    const std::string backup = std::string(name) + ".zs-old";
    bool replaced = renameat(folder, name, folder, backup.c_str()) == 0;
    if ((!replaced && errno != ENOENT) || renameat(folder, part.c_str(), folder, name) != 0) {
        reason = errno;
        if (replaced) {
            renameat(folder, backup.c_str(), folder, name);
        }
        unlinkat(folder, part.c_str(), 0);
        errno = reason;
        return failed(name);
    }
    /* The renames are only durable once the folder is synced, and the app
       reports the update as done only after this answer. A failed sync takes
       the new file back out, so the old version stays as it was. */
    if (fsync(folder) != 0) {
        reason = errno;
        unlinkat(folder, name, 0);
        if (replaced) {
            renameat(folder, backup.c_str(), folder, name);
        }
        errno = reason;
        return failed(name);
    }
    say("installed");

    char answer = 0;
    ssize_t got;
    do {
        got = read(STDIN_FILENO, &answer, 1);
    } while (got < 0 && errno == EINTR);
    if (got != 1 || answer != 'r') {
        return 0;
    }
    if (replaced ? renameat(folder, backup.c_str(), folder, name) != 0
                 : unlinkat(folder, name, 0) != 0) {
        return failed(name);
    }
    say("reverted");
    return 0;
}
