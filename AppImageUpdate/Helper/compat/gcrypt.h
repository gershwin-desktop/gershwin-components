/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* zsync2 hashes with libgcrypt, which the desktop does not otherwise need.
   This is the little of its interface that is used, on the OpenSSL (or
   LibreSSL) every supported system has, so the vendored sources stay
   unchanged. */

/* libgcrypt's own guard: where its header is installed and found first, it
   must read as already included. */
#ifndef _GCRYPT_H
#define _GCRYPT_H

#include <openssl/evp.h>
#include <stddef.h>
#include <string.h>

typedef enum gcry_md_algos {
    GCRY_MD_MD5,
    GCRY_MD_SHA1,
    GCRY_MD_SHA256
} gcry_md_algos;

typedef unsigned int gcry_error_t;

struct au_md {
    EVP_MD_CTX *context;
    int algorithm;
    unsigned char result[EVP_MAX_MD_SIZE];
    int done;
};
typedef struct au_md *gcry_md_hd_t;

static inline const EVP_MD *au_md_type(int algorithm)
{
    return algorithm == GCRY_MD_MD5 ? EVP_md5()
        : (algorithm == GCRY_MD_SHA1 ? EVP_sha1() : EVP_sha256());
}

static inline gcry_error_t gcry_md_open(gcry_md_hd_t *handle, int algorithm, unsigned int)
{
    struct au_md *md = new au_md();
    md->algorithm = algorithm;
    md->done = 0;
    md->context = EVP_MD_CTX_new();
    if (md->context == nullptr || EVP_DigestInit_ex(md->context, au_md_type(algorithm), nullptr) != 1) {
        EVP_MD_CTX_free(md->context);
        delete md;
        return 1;
    }
    *handle = md;
    return 0;
}

static inline void gcry_md_write(gcry_md_hd_t md, const void *data, size_t length)
{
    EVP_DigestUpdate(md->context, data, length);
}

static inline unsigned char *gcry_md_read(gcry_md_hd_t md, int)
{
    if (!md->done) {
        EVP_DigestFinal_ex(md->context, md->result, nullptr);
        md->done = 1;
    }
    return md->result;
}

static inline unsigned int gcry_md_get_algo_dlen(int algorithm)
{
    return static_cast<unsigned int>(EVP_MD_size(au_md_type(algorithm)));
}

static inline void gcry_md_close(gcry_md_hd_t md)
{
    EVP_MD_CTX_free(md->context);
    delete md;
}

#endif
