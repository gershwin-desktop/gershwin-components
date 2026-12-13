/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Where bectl is in the base system. */
extern NSString *const BEBectlPath;

/* Keys of the dictionaries BEParseBectlList returns. */
extern NSString *const BENameKey;        /* the boot environment's name */
extern NSString *const BEStatusKey;      /* in words, for the list */
extern NSString *const BEMountPointKey;  /* empty when not mounted */
extern NSString *const BESizeKey;
extern NSString *const BECreatedKey;
extern NSString *const BERunningKey;     /* NSNumber: the system runs from it */
extern NSString *const BENextKey;        /* NSNumber: startups use it (bectl activate) */
extern NSString *const BEOnceKey;        /* NSNumber: only the next startup uses it (activate -t) */
extern NSString *const BEMadeByKey;      /* "NextBSD" for a version NextBSD made, else empty */

/* The rows of "bectl list -H": name, active flags (N now, R on restart,
   T on the next restart only), mount point ("-" when none), space used and
   creation date, separated by tabs.  Lines that do not have all five fields
   are skipped. */
NSArray *BEParseBectlList(NSString *output);

/* Whether NextBSD's updater made the boot environment, and so may remove it
   when it keeps only the newest versions: 27.0.0-192 (also with -2, -3...),
   and the older forms default and NextBSD-27.0.0-187.  The same names
   /usr/libexec/nextbsd/bootenv-update counts as its own. */
BOOL BEIsNextBSDVersionName(NSString *name);
