/* RAMUsage.h - the memory in use on the whole machine, as the menu bar and
 * Processes both show it.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef RAM_USAGE_H
#define RAM_USAGE_H

#import <Foundation/Foundation.h>
#include <stdio.h>
#if defined(__FreeBSD__)
#include <stdint.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

/* How much memory the FreeBSD kernel's counts say is in use, in kB, the
 * way Linux's MemAvailable (which the item reads there) counts it: memory
 * kept only as a cache, which the kernel gives back as soon as a program
 * needs it, is not in use.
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

#if defined(__FreeBSD__)
/* One of the kernel's 64-bit counters, or 0 when it has none (no ZFS). */
static inline unsigned long long RAMCount64(const char *name)
{
    uint64_t value = 0;
    size_t size = sizeof(value);
    if (sysctlbyname(name, &value, &size, NULL, 0) != 0 || size != sizeof(value)) {
        return 0;
    }
    return value;
}

static inline BOOL RAMCount32(const char *name, unsigned int *value)
{
    size_t size = sizeof(*value);
    return sysctlbyname(name, value, &size, NULL, 0) == 0;
}
#endif

/* Memory in kB; NO where it cannot be read. */
static inline BOOL
RAMReadKB(unsigned long long *total, unsigned long long *used)
{
#if defined(__linux__)
    FILE *info = fopen("/proc/meminfo", "r");
    if (info == NULL) {
        return NO;
    }
    char line[256];
    unsigned long long memTotal = 0, available = 0;
    while (fgets(line, sizeof(line), info) != NULL) {
        if (sscanf(line, "MemTotal: %llu kB", &memTotal) == 1) {
            continue;
        }
        if (sscanf(line, "MemAvailable: %llu kB", &available) == 1) {
            break;
        }
    }
    fclose(info);
    *total = memTotal;
    *used = memTotal > available ? memTotal - available : 0;
    return memTotal > 0;
#elif defined(__FreeBSD__)
    unsigned long physical = 0;
    size_t size = sizeof(physical);
    unsigned int pageSize = 0, freePages = 0, inactivePages = 0;
    if (sysctlbyname("hw.physmem", &physical, &size, NULL, 0) != 0
        || !RAMCount32("hw.pagesize", &pageSize)
        || !RAMCount32("vm.stats.vm.v_free_count", &freePages)
        || !RAMCount32("vm.stats.vm.v_inactive_count", &inactivePages)) {
        return NO;
    }
    *total = physical / 1024;
    *used = RAMUsedKB(physical, (unsigned long long)freePages * pageSize,
                      (unsigned long long)inactivePages * pageSize,
                      RAMCount64("kstat.zfs.misc.arcstats.size"),
                      RAMCount64("kstat.zfs.misc.arcstats.c_min"));
    return *total > 0;
#else
    return NO;
#endif
}

#endif
