/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Included before every vendored C++ file. zsync2 reads gzip seed files
   through fopencookie, which glibc and FreeBSD have; on the other BSDs
   funopen does the same. */

#ifndef AU_ZS_COMPAT_H
#define AU_ZS_COMPAT_H

/* Upstream gets these through cpr's headers. */
#include <fstream>
#include <sstream>
#include <unistd.h>

/* by name from this folder, ahead of an installed libgcrypt's header */
#include "gcrypt.h"

#if defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)

#include <stdio.h>
#include <stdlib.h>
#include <sys/types.h>

typedef off_t off64_t;

typedef struct {
    ssize_t (*read)(void *, char *, size_t);
    ssize_t (*write)(void *, const char *, size_t);
    int (*seek)(void *, off64_t *, int);
    int (*close)(void *);
} cookie_io_functions_t;

struct au_cookie {
    void *cookie;
    cookie_io_functions_t io;
};

static inline int au_read(void *c, char *buf, int count)
{
    struct au_cookie *a = static_cast<struct au_cookie *>(c);
    return static_cast<int>(a->io.read(a->cookie, buf, count));
}

static inline int au_close(void *c)
{
    struct au_cookie *a = static_cast<struct au_cookie *>(c);
    int result = a->io.close(a->cookie);
    free(a);
    return result;
}

/* Only reading is used (mode "r"). */
static inline FILE *fopencookie(void *cookie, const char *, cookie_io_functions_t io)
{
    struct au_cookie *a = static_cast<struct au_cookie *>(malloc(sizeof(struct au_cookie)));
    if (a == nullptr) {
        return nullptr;
    }
    a->cookie = cookie;
    a->io = io;
    FILE *f = funopen(a, au_read, nullptr, nullptr, au_close);
    if (f == nullptr) {
        free(a);
    }
    return f;
}

#endif

#endif
