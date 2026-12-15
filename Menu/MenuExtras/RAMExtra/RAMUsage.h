/* RAMUsage.h - the RAM extra's count of memory in use on FreeBSD.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef RAM_USAGE_H
#define RAM_USAGE_H

/* How much memory the FreeBSD kernel's counts say is in use, in kB, the
 * way Linux's MemAvailable (which the extra reads there) and the Activity
 * Monitor of Mac OS X count it: memory kept only as a cache, which the
 * kernel gives back as soon as a program needs it, is not in use.
 *
 * - Inactive pages hold files read and programs that have ended; they are
 *   reused without being written anywhere.
 * - The ZFS ARC caches the file system. It is counted as wired memory, and
 *   it shrinks under pressure down to its minimum (arcMin); only that
 *   minimum stays taken.
 *
 * Laundry pages (dirty, reclaimable only after a write) are deliberately
 * not counted as available: they cost I/O to give back.
 *
 * All arguments are in bytes; a machine without ZFS passes 0 for both ARC
 * values. Pure C, so it can be tested without a FreeBSD kernel. */
static inline unsigned long long
RAMUsedKB(unsigned long long total, unsigned long long free,
          unsigned long long inactive, unsigned long long arc,
          unsigned long long arcMin)
{
    unsigned long long available = free + inactive;

    if (arc > arcMin)
        available += arc - arcMin;
    if (available >= total)
        return 0;
    return (total - available) / 1024;
}

#endif
