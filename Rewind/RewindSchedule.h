/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The schedule by which the system's snapshot job takes snapshots of the
 * home folder.  The job reads Library/Rewind/Schedule there every minute
 * and reports in Library/Rewind/Status; Filer shows the snapshots. */

#import <Foundation/Foundation.h>

extern NSString *const RewindJobPath;

@interface RewindSchedule : NSObject

/* The home folder is a file system of its own that keeps snapshots, and
 * the job at jobPath is installed. */
+ (BOOL)isAvailableForHome:(NSString *)home jobPath:(NSString *)jobPath;

/* "15m", "hourly", "daily", "weekly": the order of the pop-up. */
+ (NSArray *)frequencies;
/* 7, 14, 30, 90: the order of the pop-up. */
+ (NSArray *)keepChoices;

/* The file as the job reads it, the job's defaults where it says nothing. */
- (instancetype)initWithHome:(NSString *)home;

@property (nonatomic) BOOL enabled;
@property (nonatomic, copy) NSString *frequency;
/* HH:MM; only daily and weekly snapshots have a time. */
@property (nonatomic, copy) NSString *time;
@property (nonatomic, readonly) BOOL usesTime;
@property (nonatomic) NSInteger keepDays;
@property (nonatomic) BOOL thin;
@property (nonatomic) BOOL beforeUpdate;
@property (nonatomic) BOOL removeWhenLow;

+ (BOOL)isTime:(NSString *)time;

/* Writes the file atomically, keeping the lines of other keys; refuses a
 * value the job does not accept without writing. */
- (BOOL)writeWithError:(NSString **)error;
/* Asks the job for a snapshot on its next run. */
- (BOOL)requestSnapshotNowWithError:(NSString **)error;

/* What the job last reported, nil when nothing. */
- (NSDictionary *)status;
/* A sentence for the user about status; empty for nil. */
+ (NSString *)textForStatus:(NSDictionary *)status;

@end
