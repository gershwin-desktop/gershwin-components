/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTIconFile.h"
#import "BTProgramFile.h"
#include <string.h>

/* Type numbers of a 16-bit file carry a mark that they are no names. */
enum { kNumbered = 0x8000, kIconPicture = 0x8003, kIconGroup = 0x800e };

typedef struct {
    const uint8_t *bytes;
    uint64_t length;
} BTBytes;

static BOOL inside(BTBytes file, uint64_t offset, uint64_t size)
{
    return offset <= file.length && size <= file.length - offset;
}

static uint32_t read16(BTBytes file, uint64_t offset)
{
    return inside(file, offset, 2) ? (uint32_t)(file.bytes[offset] | (file.bytes[offset + 1] << 8)) : 0;
}

static uint32_t read32(BTBytes file, uint64_t offset)
{
    return read16(file, offset) | (read16(file, offset + 2) << 16);
}

static NSData *iconInIconFile(BTBytes file)
{
    return BTLargestIconPNG(file.bytes, file.length, 16,
                            ^BOOL(const uint8_t *entry, const uint8_t **bytes, uint32_t *size) {
        uint64_t at = (uint64_t)(entry - file.bytes);
        uint32_t offset = read32(file, at + 12);
        *size = read32(file, at + 8);
        if (!inside(file, offset, *size)) {
            return NO;
        }
        *bytes = file.bytes + offset;
        return YES;
    });
}

/* name is the place of the resource among those of its type when it is below
   zero, -1 being the first. */
static BOOL findIn16BitFile(BTBytes file, uint32_t type, int64_t name, const uint8_t **bytes, uint32_t *size)
{
    uint64_t header = read32(file, 0x3c);
    uint64_t table = header + read16(file, header + 0x24);
    uint32_t shift = read16(file, table);
    if (shift > 16) {
        return NO;
    }
    /* Every step goes forward by at least eight bytes, so the end of the
       file ends the search. */
    for (uint64_t at = table + 2; inside(file, at, 8) && read16(file, at) != 0;) {
        uint32_t count = read16(file, at + 2);
        uint64_t first = at + 8;
        if (read16(file, at) == type) {
            for (uint32_t i = 0; i < count && inside(file, first + (uint64_t)i * 12, 12); i++) {
                uint64_t entry = first + (uint64_t)i * 12;
                if (name < 0 ? -(name + 1) != i : read16(file, entry + 6) != ((uint64_t)name | kNumbered)) {
                    continue;
                }
                uint64_t offset = (uint64_t)read16(file, entry) << shift;
                uint64_t length = (uint64_t)read16(file, entry + 2) << shift;
                if (!inside(file, offset, length)) {
                    return NO;
                }
                *bytes = file.bytes + offset;
                *size = (uint32_t)length;
                return YES;
            }
        }
        at = first + (uint64_t)count * 12;
    }
    return NO;
}

static NSData *iconIn16BitFile(BTBytes file, int index)
{
    const uint8_t *group = NULL;
    uint32_t length = 0;
    int64_t name = index < 0 ? -(int64_t)index : -(int64_t)index - 1;
    if (!findIn16BitFile(file, kIconGroup, name, &group, &length)) {
        return nil;
    }
    return BTLargestIconPNG(group, length, 14,
                            ^BOOL(const uint8_t *entry, const uint8_t **bytes, uint32_t *size) {
        return findIn16BitFile(file, kIconPicture, entry[12] | (entry[13] << 8), bytes, size);
    });
}

@implementation BTIconFile

+ (NSData *)PNGDataOfIcon:(int)index inData:(NSData *)data
{
    BTBytes file = { [data bytes], [data length] };
    if (file.length < 6) {
        return nil;
    }
    if (memcmp(file.bytes, "\0\0\1\0", 4) == 0) {
        return iconInIconFile(file);
    }
    uint64_t header = read32(file, 0x3c);
    if (memcmp(file.bytes, "MZ", 2) == 0 && inside(file, header, 2)
        && memcmp(file.bytes + header, "NE", 2) == 0) {
        return iconIn16BitFile(file, index);
    }
    return [[BTProgramFile programFileWithData:data error:NULL] iconPNGDataAtIndex:index];
}

+ (NSData *)PNGDataOfIcon:(int)index inFile:(NSString *)path
{
    /* Reading a pipe or a device would never end. */
    NSDictionary *attributes = [[NSFileManager defaultManager] fileAttributesAtPath:path traverseLink:YES];
    if (![[attributes fileType] isEqual:NSFileTypeRegular]) {
        return nil;
    }
    return [self PNGDataOfIcon:index inData:[NSData dataWithContentsOfMappedFile:path]];
}

@end
