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

/* Whether position independent programs loaded at base lie in the addresses
 * Wine's loader reserves for the Windows program, which ends every start. */
extern BOOL BTLinuxLayerPIEBaseCollides(unsigned long long base);

/* What an administrator has to run before Wine works here, each an array of a
 * tool and its arguments; empty when nothing is to be done. installsRuntime
 * is set when one of them installs the Linux root. */
extern NSArray *BTLinuxLayerPreparation(BOOL *installsRuntime);

/* NextBSD's kernel cannot switch a Linux program to 32-bit code. */
extern BOOL BTLinuxLayerRuns32BitPrograms(void);

/* Nil when Wine can run on this computer, else what the person is told. */
extern NSString *BTLinuxLayerProblem(void);
