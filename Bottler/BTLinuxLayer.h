/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Whether this computer can run the Linux build of Wine Bottler downloads.
 * On Linux x86_64 it runs as it is. FreeBSD and NextBSD on amd64 run it
 * through the Linux compatibility of their kernel (the Linuxulator). Bottler
 * brings every library itself (Layers/README.md), so nothing has to be
 * installed below compat.linux.emul_path. The system has to have Linux's
 * /proc mounted there, which the loader of the layers needs. */

#import <Foundation/Foundation.h>

/* The folder the kernel looks into first for Linux programs, or nil when the
 * Linux compatibility is not loaded. */
extern NSString *BTLinuxLayerRoot(void);

/* Whether Linux programs see the /proc of Linux when root is that folder. */
extern BOOL BTLinuxLayerHasProc(NSString *root);

/* Whether position independent programs loaded at base lie in the addresses
 * Wine's loader reserves for the Windows program, which ends every start. */
extern BOOL BTLinuxLayerPIEBaseCollides(unsigned long long base);

/* What an administrator has to run before Wine works here, each an array of a
 * tool and its arguments; empty when nothing is to be done. */
extern NSArray *BTLinuxLayerPreparation(void);

/* NextBSD's kernel cannot switch a Linux program to 32-bit code. */
extern BOOL BTLinuxLayerRuns32BitPrograms(void);

/* Nil when Wine can run on this computer, else what the person is told. */
extern NSString *BTLinuxLayerProblem(void);
