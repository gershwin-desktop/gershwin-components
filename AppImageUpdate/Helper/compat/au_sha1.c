/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The SHA-1 functions of libzsync's sha1.h, done by OpenSSL. */

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <openssl/evp.h>

#include "sha1.h"

/* The context of libzsync has no member for a pointer; its buffer holds it. */
void SHA1Init(SHA1_CTX *context)
{
    EVP_MD_CTX *evp = EVP_MD_CTX_new();
    if (evp == NULL || EVP_DigestInit_ex(evp, EVP_sha1(), NULL) != 1) {
        abort();
    }
    memcpy(context->buffer, &evp, sizeof(evp));
}

void SHA1Update(SHA1_CTX *context, const uint8_t *data, size_t length)
{
    EVP_MD_CTX *evp;
    memcpy(&evp, context->buffer, sizeof(evp));
    if (EVP_DigestUpdate(evp, data, length) != 1) {
        abort();
    }
}

void SHA1Final(uint8_t digest[SHA1_DIGEST_LENGTH], SHA1_CTX *context)
{
    EVP_MD_CTX *evp;
    memcpy(&evp, context->buffer, sizeof(evp));
    if (EVP_DigestFinal_ex(evp, digest, NULL) != 1) {
        abort();
    }
    EVP_MD_CTX_free(evp);
}
