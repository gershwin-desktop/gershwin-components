/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "LogEntry.h"

@interface LogQuery : NSObject <NSCopying>
{
    NSString *_name;
    NSString *_processPattern;
    NSRegularExpression *_processRegex;
    NSDate *_startDate;
    NSDate *_endDate;
    NSArray *_priorityLevels;  // Array of NSNumber (LogPriority)
    NSString *_messagePattern;
    NSRegularExpression *_messageRegex;
    BOOL _alertOnMatch;
    BOOL _userDefined;   // made by the user (kept between launches), not built in
}

- (id)initWithName:(NSString *)name;

/*
 * A query as the New System Log Query panel describes it: messages of
 * processes whose name contains the process text, whose message contains
 * the message text (both plain text, any case; empty matches all), at the
 * given priority or worse (-1 for every priority).
 */
+ (LogQuery *)queryNamed:(NSString *)name
          processContains:(NSString *)process
          messageContains:(NSString *)message
             worstPriority:(NSInteger)priority;

/* the query as a property list, to keep in the defaults, and back (nil
 * when the list is not a query) */
- (NSDictionary *)propertyList;
- (id)initWithPropertyList:(NSDictionary *)plist;

- (void)setUserDefined:(BOOL)flag;
- (BOOL)isUserDefined;

// Configuration
- (void)setName:(NSString *)name;
- (void)setProcessPattern:(NSString *)pattern;
- (void)setStartDate:(NSDate *)date;
- (void)setEndDate:(NSDate *)date;
- (void)setPriorityLevels:(NSArray *)levels;
- (void)setMessagePattern:(NSString *)pattern;
- (void)setAlertOnMatch:(BOOL)alert;

// Accessors
- (NSString *)name;
- (NSString *)processPattern;
- (NSDate *)startDate;
- (NSDate *)endDate;
- (NSArray *)priorityLevels;
- (NSString *)messagePattern;
- (BOOL)alertOnMatch;

// Query execution
- (BOOL)matchesLogEntry:(LogEntry *)entry;
- (NSArray *)filterLogEntries:(NSArray *)entries;

@end
