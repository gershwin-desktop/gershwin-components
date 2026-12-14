/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Sound backend for NextBSD
 *
 * On NextBSD, /dev/dsp is audiod's system mixer (a virtual_oss), which
 * plays to the output and records from the input chosen in the system's
 * sound preferences, and moves programs' sound when they change. So the
 * devices are named as audiod names them, the ones in use are the ones
 * audiod reports, and a choice goes to SettingsHelper, which writes
 * audiod's preferences. Volume and mute stay with each device: a kernel
 * device's OSS mixer, as OSSBackend does it, or a userspace device's
 * virtual_oss control device.
 */

#import "OSSBackend.h"

@interface NextBSDBackend : OSSBackend

// YES when kern.ostype says this is NextBSD
+ (BOOL)isNextBSD;

@end
