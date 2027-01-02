/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The zone table, the map projection and how the system is told about a zone
 * or a hardware clock.  No AppKit controls and nothing privileged here. */

#import <Foundation/Foundation.h>

/* How a system records that its hardware clock keeps UTC. */
typedef NS_ENUM(NSInteger, TZClockStorage) {
  TZClockStorageNone,
  /* Third line of /etc/adjtime. */
  TZClockStorageAdjtime,
  /* /etc/wall_cmos_clock exists for local time, see adjkerntz(8). */
  TZClockStorageWallFile
};

@interface TZZone : NSObject
@property (nonatomic, copy) NSString *countryCode;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *comment;
@property (nonatomic) double latitude;
@property (nonatomic) double longitude;
@end

@interface TimeZoneRules : NSObject
+ (BOOL)parseCoordinates:(NSString *)text latitude:(double *)latitude longitude:(double *)longitude;
/* The content of zone.tab; nil when a line of it cannot be read. */
+ (NSArray *)zonesFromTable:(NSString *)table;
+ (TZZone *)zoneNamed:(NSString *)name inZones:(NSArray *)zones;

+ (TZClockStorage)clockStorageForSystem:(NSString *)system;
+ (BOOL)adjtimeIsUTC:(NSString *)content;
+ (NSString *)adjtimeContentForUTC:(BOOL)utc;
/* Arguments of sudo; the zone must come from the table. */
+ (NSArray *)sudoArgumentsForZone:(NSString *)zone;
+ (NSArray *)sudoArgumentsForUTC:(BOOL)utc storage:(TZClockStorage)storage;
@end
