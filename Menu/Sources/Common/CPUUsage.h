/* CPUUsage.h - the load of all processors together, as the menu bar and
 * Processes both show it.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef CPU_USAGE_H
#define CPU_USAGE_H

#import <Foundation/Foundation.h>
#include <stdio.h>
#if defined(__FreeBSD__)
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

/* The kernel's counts since boot; NO where they cannot be read. */
static inline BOOL
CPUReadTicks(unsigned long long *total, unsigned long long *idle)
{
#if defined(__linux__)
    FILE *stat = fopen("/proc/stat", "r");
    unsigned long long user, nice, system, idleTicks, iowait = 0, irq = 0, softirq = 0, steal = 0;
    int matched = stat != NULL ? fscanf(stat, "cpu %llu %llu %llu %llu %llu %llu %llu %llu", &user,
                                        &nice, &system, &idleTicks, &iowait, &irq, &softirq, &steal)
                               : 0;
    if (stat != NULL) {
        fclose(stat);
    }
    if (matched < 4) {
        return NO;
    }
    *total = user + nice + system + idleTicks + iowait + irq + softirq + steal;
    *idle = idleTicks;
    return YES;
#elif defined(__FreeBSD__)
    long times[5];
    size_t size = sizeof(times);
    if (sysctlbyname("kern.cp_time", times, &size, NULL, 0) != 0) {
        return NO;
    }
    /* User, nice, system and idle: the time programs and the kernel
       working for them take; interrupt time is not counted. */
    *total = (unsigned long long)(times[0] + times[1] + times[2] + times[4]);
    *idle = (unsigned long long)times[4];
    return YES;
#else
    return NO;
#endif
}

#endif
