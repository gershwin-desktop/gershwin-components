/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Whether this computer can run the Linux build of Wine Bottler downloads.
 * On Linux x86_64 it runs as it is. FreeBSD and NextBSD on amd64 run it
 * through the Linux compatibility of their kernel (the Linuxulator), which
 * takes the C library and everything Wine links from the Linux root at
 * compat.linux.emul_path: a Devuan root from Install Devuan Runtime or
 * nextbsd-linux-bootstrap, or the one of the FreeBSD ports. */

#import <Foundation/Foundation.h>

/* The libraries Wine cannot start or show a window without; the others it
 * opens when they are there. */
extern NSArray *BTLinuxLayerLibraries(void);

/* The Linux root the kernel runs Linux programs with, or nil when the
 * Linux compatibility is not loaded. */
extern NSString *BTLinuxLayerRoot(void);

/* The libraries of BTLinuxLayerLibraries() the root at root lacks, in that
 * order; empty when Wine can run with it. */
extern NSArray *BTLinuxLayerMissingLibraries(NSString *root);

/* Nil when Wine can run on this computer, else what the person is told. */
extern NSString *BTLinuxLayerProblem(void);
