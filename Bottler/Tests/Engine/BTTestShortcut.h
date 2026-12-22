/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Makes shortcuts for the tests: real ones carry names and pictures of
   their makers. */

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdlib.h>

static inline void putNumber(NSMutableData *data, uint32_t value, int size)
{
    for (int i = 0; i < size; i++) {
        uint8_t byte = (uint8_t)(value >> (8 * i));
        [data appendBytes:&byte length:1];
    }
}

/* wideTarget NO writes the path only in the old, one-byte form. */
static inline NSData *makeShortcut(NSString *target, NSString *folder, NSString *arguments, NSString *icon, int index,
                                   BOOL wideTarget)
{
    static const uint8_t identifier[16] = { 0x01, 0x14, 0x02, 0, 0, 0, 0, 0, 0xc0, 0, 0, 0, 0, 0, 0, 0x46 };
    NSMutableData *data = [NSMutableData data];
    putNumber(data, 0x4c, 4);
    [data appendBytes:identifier length:16];
    putNumber(data, 0x81 | (target != nil ? 0x02 : 0) | (folder != nil ? 0x10 : 0) | (arguments != nil ? 0x20 : 0)
              | (icon != nil ? 0x40 : 0), 4);
    [data increaseLengthBy:32];
    putNumber(data, (uint32_t)index, 4);
    [data increaseLengthBy:16];
    putNumber(data, 5, 2);
    [data increaseLengthBy:5];
    if (target != nil) {
        NSData *narrow = [target dataUsingEncoding:NSWindowsCP1252StringEncoding allowLossyConversion:YES];
        NSData *wide = [target dataUsingEncoding:NSUTF16LittleEndianStringEncoding];
        uint32_t header = wideTarget ? 0x24 : 0x1c;
        uint32_t wideStart = header + (uint32_t)[narrow length] + 1;
        putNumber(data, wideStart + (wideTarget ? (uint32_t)[wide length] + 2 : 0), 4);
        putNumber(data, header, 4);
        putNumber(data, 1, 4);
        putNumber(data, 0, 4);
        putNumber(data, header, 4);
        putNumber(data, 0, 4);
        putNumber(data, 0, 4);
        if (wideTarget) {
            putNumber(data, wideStart, 4);
            putNumber(data, 0, 4);
        }
        [data appendData:narrow];
        putNumber(data, 0, 1);
        if (wideTarget) {
            [data appendData:wide];
            putNumber(data, 0, 2);
        }
    }
    NSString *texts[3] = { folder, arguments, icon };
    for (int i = 0; i < 3; i++) {
        if (texts[i] != nil) {
            putNumber(data, (uint32_t)[texts[i] length], 2);
            [data appendData:[texts[i] dataUsingEncoding:NSUTF16LittleEndianStringEncoding]];
        }
    }
    putNumber(data, 0, 4);
    return data;
}
