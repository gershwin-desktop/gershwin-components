/*
 * config.h - what libetpan's configure script would find on the systems
 * Gershwin supports (Linux, FreeBSD, OpenBSD, NextBSD).  Mail builds the
 * low-level IMAP, SMTP, IMF and MIME layers only, so nothing here asks for a
 * library a Gershwin system does not have: no OpenSSL or GnuTLS (Mail brings
 * its own TLS driver), no SASL, no curl, no LMDB.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LIBETPAN_GERSHWIN_CONFIG_H
#define LIBETPAN_GERSHWIN_CONFIG_H

#define HAVE_ARPA_INET_H 1
#define HAVE_CTYPE_H 1
#define HAVE_DLFCN_H 1
#define HAVE_FCNTL_H 1
#define HAVE_GETOPT_LONG 1
#define HAVE_GETPAGESIZE 1
#define HAVE_ICONV 1
#define HAVE_INTTYPES_H 1
#define HAVE_IPV6 1
#define HAVE_LIMITS_H 1
#define HAVE_MMAP 1
#define HAVE_NETDB_H 1
#define HAVE_NETINET_IN_H 1
#define HAVE_PTHREAD_H 1
#define HAVE_SETENV 1
#define HAVE_STDINT_H 1
#define HAVE_STDIO_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRINGS_H 1
#define HAVE_STRING_H 1
#define HAVE_SYS_MMAN_H 1
#define HAVE_SYS_PARAM_H 1
#define HAVE_SYS_SELECT_H 1
#define HAVE_SYS_SOCKET_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UNISTD_H 1
#define HAVE_ZLIB 1
#define HAVE_CFNETWORK 0

#define LIBETPAN_REENTRANT 1
#define LIBETPAN_VERSION "2.0.1"
#define LIBETPAN_VERSION_MAJOR 2
#define LIBETPAN_VERSION_MINOR 0
#define LIBETPAN_VERSION_MICRO 1

#define PACKAGE "libetpan"
#define PACKAGE_BUGREPORT "libetpan-devel@lists.sourceforge.net"
#define PACKAGE_NAME "libetpan"
#define PACKAGE_STRING "libetpan 2.0.1"
#define PACKAGE_TARNAME "libetpan"
#define PACKAGE_URL ""
#define PACKAGE_VERSION "2.0.1"
#define STDC_HEADERS 1
#define UNSTRICT_SYNTAX 1
#define VERSION "2.0.1"

#endif
