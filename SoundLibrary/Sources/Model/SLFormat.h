/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLFormat_h
#define SLFormat_h

#import <Foundation/Foundation.h>

/// "1 song", "1,234 songs".
NSString *SLFormatSongCount(NSUInteger count);
/// "1,234": US English digit grouping, the same on every system.
NSString *SLFormatInteger(long long n);
/// A song's length: "3:05", "1:02:03".
NSString *SLFormatTime(NSTimeInterval seconds);
/// A list's length: "49.5 minutes", "1.2 hours", "3.2 days".
NSString *SLFormatTotalTime(NSTimeInterval seconds);
/// "512 KB", "68.2 MB", "5.6 GB".
NSString *SLFormatSize(long long bytes);
/// "1:23", "1:02:03", "83" or "1:23.5" in seconds; -1 for anything else.
NSTimeInterval SLParseTime(NSString *text);
/// The line under the list: "1,234 songs, 3.2 days, 5.6 GB"; empty for
/// no songs.
NSString *SLFormatStatusLine(NSUInteger count, NSTimeInterval seconds, long long bytes);

#endif /* SLFormat_h */
