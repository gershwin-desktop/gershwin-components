/* t_RAMUsage.m - ObjectTesting coverage for RAMUsedKB, the RAM extra's
 * count of memory in use on FreeBSD: caches the kernel gives back are not
 * in use, and the result is in kB like Linux's /proc/meminfo.  Headless,
 * no FreeBSD kernel required.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "RAMUsage.h"
#import "CPUUsage.h"

#define MB (1024ULL * 1024ULL)
#define GB (1024ULL * MB)

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    PASS(RAMUsedKB(16 * GB, 14 * GB, 0, 0, 0) == 2 * MB,
         "counts what is not free, in kB");
    PASS(RAMUsedKB(16 * GB, 12 * GB, 2 * GB, 0, 0) == 2 * MB,
         "inactive pages are not in use");
    PASS(RAMUsedKB(16 * GB, 10 * GB, 0, 4 * GB, 512 * MB) == 2 * MB + 512 * 1024,
         "the ARC is not in use above its minimum");
    PASS(RAMUsedKB(16 * GB, 13 * GB, 0, 256 * MB, 512 * MB) == 3 * MB,
         "an ARC below its minimum frees nothing");
    PASS(RAMUsedKB(8 * GB, 6 * GB, 1 * GB, 0, 0) == 1 * MB,
         "a machine without ZFS counts free and inactive pages only");
    PASS(RAMUsedKB(16 * GB, 13 * GB, 0, 512 * MB, 512 * MB) == 3 * MB,
         "an ARC exactly at its minimum frees nothing");
    PASS(RAMUsedKB(4 * GB, 3 * GB, 2 * GB, 1 * GB, 0) == 0,
         "free, inactive and ARC together above total never go below zero");
    /* Reading 3 GB of files moves free memory into the ARC: what is in use
       stays the same. */
    PASS(RAMUsedKB(16 * GB, 13 * GB, 1 * GB, 512 * MB, 512 * MB)
         == RAMUsedKB(16 * GB, 10 * GB, 1 * GB, 3 * GB + 512 * MB, 512 * MB),
         "reading files does not make memory in use grow");
    PASS(RAMUsedKB(4 * GB, 3 * GB, 2 * GB, 0, 0) == 0,
         "counters taken at different moments never go below zero");

    /* The menu shows "used / total GB", dividing both by 1024 * 1024 as
       for Linux's kB. */
    {
        unsigned long long total = 16 * GB;
        NSString *shown = [NSString stringWithFormat:@"%.1f / %.1f GB",
            (double)RAMUsedKB(total, 13 * GB + 512 * MB, 0, 0, 0) / (1024 * 1024),
            (double)(total / 1024) / (1024 * 1024)];

        PASS_EQUAL(shown, @"2.5 / 16.0 GB", "the count is in the unit the menu expects");
    }

#if defined(__linux__) || defined(__FreeBSD__)
    {
        unsigned long long total = 0, used = 0;

        PASS(RAMReadKB(&total, &used) && used > 0 && used < total,
             "the running system's memory in use is read");

        PASS(CPUReadTicks(&total, &used) && used > 0 && used < total,
             "the running system's processor times are read");
    }
#endif

    [arp release];
    return 0;
}
