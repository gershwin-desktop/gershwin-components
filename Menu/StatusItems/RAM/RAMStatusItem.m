/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The memory in use on the bar: what programs hold, without what the
 * kernel only keeps as a cache and gives back on demand. */

#import "StatusItemRefresh.h"
#import "RAMUsage.h"

/* Often enough that the figure follows a program that starts working,
   seldom enough that reading it costs nothing noticeable. */
static const NSTimeInterval RAMRefreshSeconds = 2.0;

@interface RAMStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* Memory in kB; NO where it cannot be read. The tests answer in its place. */
- (BOOL)readTotalKB:(unsigned long long *)total usedKB:(unsigned long long *)used;
@property (nonatomic, readonly) double usage;
@end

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
    return RAMReadKB(total, used);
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
