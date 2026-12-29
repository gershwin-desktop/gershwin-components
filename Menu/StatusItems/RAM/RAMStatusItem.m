/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The memory in use on the bar: what programs hold, without what the
 * kernel only keeps as a cache and gives back on demand. */

#import "StatusItemRefresh.h"
#include <stdio.h>
#if defined(__FreeBSD__)
#include <stdint.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#import "RAMUsage.h"
#endif

/* Often enough that the figure follows a program that starts working,
   seldom enough that reading it costs nothing noticeable. */
static const NSTimeInterval RAMRefreshSeconds = 2.0;

@interface RAMStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* Memory in kB; NO where it cannot be read. */
- (BOOL)readTotalKB:(unsigned long long *)total usedKB:(unsigned long long *)used;
@property (nonatomic, readonly) double usage;
@end

#if defined(__FreeBSD__)
/* One of the kernel's 64-bit counters, or 0 when it has none (no ZFS). */
static unsigned long long RAMCount64(const char *name)
{
    uint64_t value = 0;
    size_t size = sizeof(value);
    if (sysctlbyname(name, &value, &size, NULL, 0) != 0 || size != sizeof(value)) {
        return 0;
    }
    return value;
}

static BOOL RAMCount32(const char *name, unsigned int *value)
{
    size_t size = sizeof(*value);
    return sysctlbyname(name, value, &size, NULL, 0) == 0;
}
#endif

@implementation RAMStatusItem
{
    StatusItemRefresh *_refresher;
    unsigned long long _totalKB;
    unsigned long long _usedKB;
}

- (instancetype)init
{
    self = [super init];
    _item = StatusItemMake(self, @"RAM");
    if (_item == nil) {
        return nil;
    }
    __weak RAMStatusItem *weakSelf = self;
    _refresher = [[StatusItemRefresh alloc] initWithItem:_item interval:RAMRefreshSeconds
                                                  action:^{ [weakSelf refresh]; }];
    return self;
}

- (BOOL)readTotalKB:(unsigned long long *)total usedKB:(unsigned long long *)used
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

- (void)refresh
{
    unsigned long long total = 0, used = 0;
    if ([self readTotalKB:&total usedKB:&used]) {
        _totalKB = total;
        _usedKB = used;
        _usage = 100.0 * (double)used / (double)total;
    }
    StatusItemShow(_item, [NSString stringWithFormat:@"%.0f%%", _usage],
                   StatusItemImage([self class], @"ram"), @"00%");
}

- (void)fillMenu:(NSMenu *)menu
{
    NSString *share = [NSString stringWithFormat:NSLocalizedString(@"RAM: %.0f%%",
                                                                   @"RAM extra: memory in use"),
                                                 _usage];
    StatusItemAddLine(menu, share, NULL, nil);
    if (_totalKB == 0) {
        return;
    }
    double kbPerUnit = _totalKB > 1024 * 1024 ? 1024.0 * 1024.0 : 1024.0;
    NSString *format = _totalKB > 1024 * 1024 ? @"%.1f / %.1f GB" : @"%.0f / %.0f MB";
    NSString *amount = [NSString stringWithFormat:format, (double)_usedKB / kbPerUnit,
                                                  (double)_totalKB / kbPerUnit];
    StatusItemAddLine(menu, amount, NULL, nil);
}

@end
