/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Small icon files, whole ones and in 16-bit libraries.
 */

#import "../Unit/BTTestPE.h"

/* A square picture of one color as an icon holds it, 32 bits a pixel. */
static inline NSData *testPicture(uint32_t side, uint32_t color)
{
    NSMutableData *data = [NSMutableData data];
    BTPut32(data, 40);
    BTPut32(data, side);
    BTPut32(data, side * 2);
    BTPut16(data, 1);
    BTPut16(data, 32);
    [data increaseLengthBy:24];
    for (uint32_t i = 0; i < side * side; i++) {
        BTPut32(data, 0xff000000u | color);
    }
    [data increaseLengthBy:(side + 31) / 32 * 4 * side];
    return data;
}

/* The directory of an icon; reference and size of its last field differ
   between a file of its own and a program. */
static inline void putIconEntry(NSMutableData *data, uint32_t side, uint32_t bits, uint32_t size)
{
    uint8_t head[4] = { (uint8_t)side, (uint8_t)side, 0, 0 };
    [data appendBytes:head length:4];
    BTPut16(data, 1);
    BTPut16(data, bits);
    BTPut32(data, size);
}

static inline NSMutableData *iconHeader(NSUInteger count)
{
    NSMutableData *data = [NSMutableData data];
    BTPut16(data, 0);
    BTPut16(data, 1);
    BTPut16(data, (uint32_t)count);
    return data;
}

/* pictures: each side, NSData. */
static inline NSMutableData *testIconFile(NSArray *pictures)
{
    NSMutableData *data = iconHeader([pictures count]);
    uint32_t offset = 6 + 16 * (uint32_t)[pictures count];
    for (NSArray *picture in pictures) {
        uint32_t size = (uint32_t)[[picture lastObject] length];
        putIconEntry(data, [[picture objectAtIndex:0] unsignedIntValue], 32, size);
        BTPut32(data, offset);
        offset += size;
    }
    for (NSArray *picture in pictures) {
        [data appendData:[picture lastObject]];
    }
    return data;
}

static inline NSData *testIconGroup(uint32_t side, uint32_t number)
{
    NSMutableData *data = iconHeader(1);
    putIconEntry(data, side, 32, 0);
    BTPut16(data, number);
    return data;
}

/* One icon with one picture for each color; the first has the number 7, the
   next 8 and so on. */
static inline NSMutableData *testProgramWithIcons(NSArray *colors)
{
    NSMutableArray *resources = [NSMutableArray array];
    NSMutableArray *groups = [NSMutableArray array];
    for (NSUInteger i = 0; i < [colors count]; i++) {
        NSData *picture = testPicture(4, [[colors objectAtIndex:i] unsignedIntValue]);
        [resources addObject:@[@3, @(i + 1), picture]];
        [groups addObject:@[@14, @(i + 7), testIconGroup(4, (uint32_t)i + 1)]];
    }
    return BTTestPE(@{ @"resources": [resources arrayByAddingObjectsFromArray:groups] });
}

/* The same as a library of 16-bit Windows. */
static inline NSMutableData *testIconLibrary(NSArray *colors)
{
    const uint32_t shift = 4;
    uint32_t count = (uint32_t)[colors count];
    NSMutableData *file = [NSMutableData dataWithLength:0x80];
    [file replaceBytesInRange:NSMakeRange(0, 2) withBytes:"MZ"];
    BTSet32(file, 0x3c, 0x40);
    [file replaceBytesInRange:NSMakeRange(0x40, 2) withBytes:"NE"];
    BTSet16(file, 0x40 + 0x24, 0x40);
    BTPut16(file, shift);
    NSUInteger tables = [file length];
    [file increaseLengthBy:2 * (8 + count * 12) + 2];
    for (uint32_t t = 0; t < 2; t++) {
        NSUInteger table = tables + t * (8 + count * 12);
        BTSet16(file, table, t == 0 ? 0x800e : 0x8003);
        BTSet16(file, table + 2, count);
        for (uint32_t i = 0; i < count; i++) {
            while ([file length] % (1u << shift) != 0) {
                [file increaseLengthBy:1];
            }
            NSData *content = t == 0 ? testIconGroup(4, i + 1)
                                     : testPicture(4, [[colors objectAtIndex:i] unsignedIntValue]);
            NSUInteger entry = table + 8 + i * 12;
            BTSet16(file, entry, (uint32_t)[file length] >> shift);
            BTSet16(file, entry + 2, ((uint32_t)[content length] + (1u << shift) - 1) >> shift);
            BTSet16(file, entry + 6, 0x8000 | (t == 0 ? i + 7 : i + 1));
            [file appendData:content];
        }
    }
    while ([file length] % (1u << shift) != 0) {
        [file increaseLengthBy:1];
    }
    return file;
}
