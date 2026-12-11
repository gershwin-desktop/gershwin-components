/*
 * libetpan-config.h - the public configuration header libetpan's configure
 * script writes, fixed for the systems Gershwin supports.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LIBETPAN_CONFIG_H
#define LIBETPAN_CONFIG_H

#include <limits.h>
#ifndef PATH_MAX
#define PATH_MAX 4096
#endif
#include <sys/param.h>
#include <inttypes.h>

#define MAIL_DIR_SEPARATOR '/'
#define MAIL_DIR_SEPARATOR_S "/"

#define LIBETPAN_HAS_JMAP 0
#define LIBETPAN_HAS_JSON 0
#define LIBETPAN_HAS_FEED 0

#define LIBETPAN_EXPORT

#endif
