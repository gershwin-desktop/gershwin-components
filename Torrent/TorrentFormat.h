/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

/* Formats numbers the way Transmission does: decimal units (kB, MB) because
 * network speeds and disk sizes are quoted so, and precision that shrinks as
 * the value grows. */
@interface TorrentFormat : NSObject

/* "None" for nothing, like Transmission's torrent list. */
+ (NSString *)storageString: (unsigned long long)bytes;
+ (NSString *)speedString: (double)kiloBytesPerSecond;
+ (NSString *)downloadSpeedString: (double)kiloBytesPerSecond;
+ (NSString *)uploadSpeedString: (double)kiloBytesPerSecond;
+ (NSString *)percentString: (double)percent;

/* "None" for -1 and infinity for -2, as libtransmission encodes them. */
+ (NSString *)ratioString: (double)ratio;

/* A duration rounded down to its largest unit: "3 hours". */
+ (NSString *)timeString: (NSTimeInterval)seconds;

/* Minutes since midnight as "HH:mm", and back; -1 for anything else. */
+ (NSString *)timeOfDayString: (NSInteger)minutes;
+ (NSInteger)minutesFromTimeOfDay: (NSString *)text;

/* A date as the details show it; "Never" for 0. */
+ (NSString *)dateString: (NSTimeInterval)secondsSince1970;

@end
