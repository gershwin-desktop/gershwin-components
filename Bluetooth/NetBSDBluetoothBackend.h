/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NextBSDBluetoothBackend.h"

/* NetBSD's stack, through netbsd-bluetooth (netbsd-bluetooth.c), which has
   the command line of NextBSD's bluetooth(8). What differs is that there
   is no service behind it: the verbs that change something run as root
   through sudo, and answering a pairing question is what runs the pairing. */
@interface NetBSDBluetoothBackend : NextBSDBluetoothBackend
{
    NSString *sudoPath;
}

+ (BOOL)isSupportedSystem;

/* The installed tool, through sudo. */
- (id)init;
/* Another program with the same interface, run without sudo, for tests. */
- (id)initWithToolPath:(NSString *)path;

@end
