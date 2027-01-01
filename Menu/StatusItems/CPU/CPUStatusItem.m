/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The processor load on the bar, from the busy and idle time the kernel
 * counted since the last reading. */

#import "StatusItemRefresh.h"
#import "CPUUsage.h"

/* Often enough that the figure follows a program that starts working,
   seldom enough that reading it costs nothing noticeable. */
static const NSTimeInterval CPURefreshSeconds = 2.0;

@interface CPUStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* The kernel's counts since boot; NO where they cannot be read. The tests
   answer in its place. */
- (BOOL)readTotalTicks:(unsigned long long *)total idleTicks:(unsigned long long *)idle;
@property (nonatomic, readonly) double usage;
@end

@implementation CPUStatusItem
{
    StatusItemRefresh *_refresher;
    unsigned long long _lastTotal;
    unsigned long long _lastIdle;
}

- (instancetype)init
{
    self = [super init];
    _item = StatusItemMake(self, @"CPU");
    if (_item == nil) {
        return nil;
    }
    __weak CPUStatusItem *weakSelf = self;
    _refresher = [[StatusItemRefresh alloc] initWithItem:_item interval:CPURefreshSeconds
                                                  action:^{ [weakSelf refresh]; }];
    return self;
}

- (BOOL)readTotalTicks:(unsigned long long *)total idleTicks:(unsigned long long *)idle
{
    return CPUReadTicks(total, idle);
}

/* The share of the time since the last reading the processors were busy;
   the first reading only sets the starting point. */
- (void)refresh
{
    unsigned long long total = 0, idle = 0;
    if ([self readTotalTicks:&total idleTicks:&idle]) {
        if (_lastTotal > 0 && total > _lastTotal) {
            _usage = 100.0 * (1.0 - (double)(idle - _lastIdle) / (double)(total - _lastTotal));
        }
        _lastTotal = total;
        _lastIdle = idle;
    }
    StatusItemShow(_item, [NSString stringWithFormat:@"%.0f%%", _usage],
                   StatusItemImage([self class], @"cpu"), @"00%");
}

- (void)fillMenu:(NSMenu *)menu
{
    NSString *load = [NSString stringWithFormat:NSLocalizedString(@"CPU: %.0f%%",
                                                                  @"CPU extra: processor load"),
                                                _usage];
    StatusItemAddLine(menu, load, NULL, nil);
}

@end
