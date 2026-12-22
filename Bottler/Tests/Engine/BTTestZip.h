/* A small zip file made for a test, with files that are stored as they are.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestShortcut.h"
#include <zlib.h>

/* files: names and contents in turn; method is claimed, not used. */
static inline NSData *testZip(NSArray *files, uint32_t method)
{
    NSMutableData *zip = [NSMutableData data];
    NSMutableData *directory = [NSMutableData data];
    for (NSUInteger i = 0; i + 1 < [files count]; i += 2) {
        NSData *name = [[files objectAtIndex:i] dataUsingEncoding:NSUTF8StringEncoding];
        id given = [files objectAtIndex:i + 1];
        NSData *content = [given isKindOfClass:[NSData class]] ? given : [given dataUsingEncoding:NSUTF8StringEncoding];
        uint32_t sum = (uint32_t)crc32(0, [content bytes], (uInt)[content length]);
        uint32_t start = (uint32_t)[zip length];
        for (int part = 0; part < 2; part++) {
            NSMutableData *data = part == 0 ? zip : directory;
            putNumber(data, part == 0 ? 0x04034b50 : 0x02014b50, 4);
            putNumber(data, 20, part == 0 ? 2 : 4);
            putNumber(data, 0x800, 2);
            putNumber(data, method, 2);
            putNumber(data, 0, 4);
            putNumber(data, sum, 4);
            putNumber(data, (uint32_t)[content length], 4);
            putNumber(data, (uint32_t)[content length], 4);
            putNumber(data, (uint32_t)[name length], 2);
            putNumber(data, 0, 2);
            if (part == 1) {
                [data increaseLengthBy:10];
                putNumber(data, start, 4);
            }
            [data appendData:name];
        }
        [zip appendData:content];
    }
    uint32_t start = (uint32_t)[zip length];
    [zip appendData:directory];
    putNumber(zip, 0x06054b50, 4);
    putNumber(zip, 0, 4);
    putNumber(zip, (uint32_t)[files count] / 2, 2);
    putNumber(zip, (uint32_t)[files count] / 2, 2);
    putNumber(zip, (uint32_t)[directory length], 4);
    putNumber(zip, start, 4);
    putNumber(zip, 0, 2);
    return zip;
}
