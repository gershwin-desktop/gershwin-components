/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The only part of an update that runs as root. The application starts it
   through sudo before the download, so that the password is asked for while
   the user is there, and then talks to it:

     prints "ready"      it made the new file, and sends it, open, over the
                         socket that is its standard input
     reads "f"           what is in the file so far can go to the disk
     reads "i"           the file is complete and nobody writes to it anymore
     prints "installed"  the file is in place, a replaced one is .zs-old
     reads "r"           the user does not want the new version
     prints "reverted"   everything is as it was

   The end of the input ends it at any time; a file that is not complete by
   then is removed. The new file is filled by a program of the user, so that
   nothing from the network is handled as root and nothing is copied. It is
   private to root until it is complete, and no path comes from the user that
   would be opened as root. */

#include "install.h"

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <unistd.h>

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

/* Gives the other side of standard input the open file. */
static bool sendFile(int file)
{
    char byte = 0;
    struct iovec data = { &byte, 1 };
    union {
        struct cmsghdr header;
        char space[CMSG_SPACE(sizeof(int))];
    } control;
    std::memset(&control, 0, sizeof(control));
    struct msghdr message;
    std::memset(&message, 0, sizeof(message));
    message.msg_iov = &data;
    message.msg_iovlen = 1;
    message.msg_control = control.space;
    message.msg_controllen = sizeof(control.space);
    struct cmsghdr *header = CMSG_FIRSTHDR(&message);
    header->cmsg_level = SOL_SOCKET;
    header->cmsg_type = SCM_RIGHTS;
    header->cmsg_len = CMSG_LEN(sizeof(int));
    std::memcpy(CMSG_DATA(header), &file, sizeof(int));
    ssize_t sent;
    do {
        sent = sendmsg(STDIN_FILENO, &message, 0);
    } while (sent < 0 && errno == EINTR);
    return sent == 1;
}

/* The next order, 0 at the end of the input. */
static char nextOrder()
{
    char order = 0;
    ssize_t got;
    do {
        got = read(STDIN_FILENO, &order, 1);
    } while (got < 0 && errno == EINTR);
    return got == 1 ? order : 0;
}

/* Waits until the user's program has filled the file. */
static bool waitUntilComplete(int file, long long length)
{
    for (;;) {
        switch (nextOrder()) {
        case 'f':
            /* Done while the rest arrives, so that little is left for the
               end, when the user waits for nothing else. */
            if (fsync(file) != 0) {
                return false;
            }
            break;
        case 'i': {
            struct stat written;
            if (fstat(file, &written) != 0) {
                return false;
            }
            if (written.st_size != length) {
                errno = EIO;
                return false;
            }
            return true;
        }
        default:
            errno = ECANCELED;
            return false;
        }
    }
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

    const std::string part = std::string(name) + ".part-" + std::to_string(getpid());
    int file = openat(folder, part.c_str(), O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (file < 0) {
        return failed(part.c_str());
    }
    bool complete = sendFile(file);
    if (complete) {
        say("ready");
        complete = waitUntilComplete(file, length);
    }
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

    if (nextOrder() != 'r') {
        return 0;
    }
    if (replaced ? renameat(folder, backup.c_str(), folder, name) != 0
                 : unlinkat(folder, name, 0) != 0) {
        return failed(name);
    }
    say("reverted");
    return 0;
}
