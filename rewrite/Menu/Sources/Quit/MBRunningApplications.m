/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBRunningApplications.h"
#import "MBXFocus.h"

NSArray *MBRunningApplicationsFromRecords(NSArray *records)
{
    NSMutableDictionary *namesByPid = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    for (NSDictionary *record in records) {
        NSString *name = record[@"class"];
        NSNumber *pid = record[@"pid"];
        if ([name length] == 0 || [pid intValue] <= 0) {
            continue;
        }
        if (namesByPid[pid] == nil) {
            [order addObject:pid];
        }
        namesByPid[pid] = name;
    }
    NSMutableArray *applications = [NSMutableArray array];
    for (NSNumber *pid in order) {
        [applications addObject:@{ @"name": namesByPid[pid], @"pid": pid }];
    }
    return applications;
}

NSArray *MBRunningApplicationsOnDisplay(Display *display)
{
    NSMutableArray *records = [NSMutableArray array];
    for (NSNumber *window in MBXClientList(display)) {
        NSDictionary *record = MBXWindowRecord(display, (Window)[window unsignedLongValue]);
        if (record != nil) {
            [records addObject:record];
        }
    }
    return MBRunningApplicationsFromRecords(records);
}
