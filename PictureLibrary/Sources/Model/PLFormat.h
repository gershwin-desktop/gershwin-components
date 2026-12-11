/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLFormat_h
#define PLFormat_h

#import <Foundation/Foundation.h>

/// "1 photo", "1,234 photos".
NSString *PLPhotoCount(NSUInteger count);
/// "1 event", "12 events".
NSString *PLEventCount(NSUInteger count);
/// A number with thousands separated: "1,234".
NSString *PLGroupedNumber(NSUInteger n);
/// "512 KB", "2.4 MB", "1.1 GB".
NSString *PLByteSize(long long bytes);
/// "Jun 1, 2024".
NSString *PLShortDate(NSDate *date);
/// "June 1, 2024 at 14:30".
NSString *PLLongDate(NSDate *date);
/// A span of days as an event shows it: "Jun 1, 2024",
/// "Jun 1 - 3, 2024", "Jun 30 - Jul 2, 2024", "Dec 30, 2023 - Jan 2, 2024".
NSString *PLDateSpan(NSDate *start, NSDate *end);
/// "4000 x 3000".
NSString *PLPixelSize(NSInteger width, NSInteger height);

#endif /* PLFormat_h */
