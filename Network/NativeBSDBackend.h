/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The network backend for OpenBSD and NetBSD.
 *
 * BSDBackend knows FreeBSD: wlan(4) clones made of a physical card, sysrc,
 * the text of FreeBSD's ifconfig.  Here the card itself (iwm0, athn0) is the
 * WLAN interface, and the kernel is asked about it directly (bsd-wlan.h),
 * without root.  Changes go through network-helper as on FreeBSD, which on
 * these systems uses only their base system: ifconfig and dhcpleased on
 * OpenBSD, wpa_supplicant and dhcpcd on NetBSD. */

#import "BSDBackend.h"

@interface NativeBSDBackend : BSDBackend

/* YES on OpenBSD and NetBSD. */
+ (BOOL)isSupportedSystem;

/* The networks heard so far, or, rescanning, after having looked again. */
- (NSArray *)scanForWLANsRescanning:(BOOL)rescanning;

/* The names of the networks joined by themselves, from the text of a
   hostname.if(5) file (OpenBSD) or of wpa_supplicant.conf (NetBSD). */
+ (NSArray *)networkNamesInHostnameFile:(NSString *)text;
+ (NSArray *)networkNamesInSupplicantFile:(NSString *)text;

/* "10.0.2.15/24", as NetBSD's ifconfig prints addresses, taken apart. */
+ (BOOL)getAddress:(NSString **)address subnetMask:(NSString **)mask ofPrefix:(NSString *)text;

@end
