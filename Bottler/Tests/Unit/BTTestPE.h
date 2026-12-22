/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Assembles small Windows program files for the tests: the headers, one
 * section at address 0x1000 and what the options ask for in it.
 */

#import <Foundation/Foundation.h>
#include <stdint.h>

enum { kTestSectionAddress = 0x1000, kTestSectionOffset = 0x400, kTestImageBase = 0x400000 };

static inline void BTPut16(NSMutableData *data, uint32_t value)
{
    uint8_t p[2] = { (uint8_t)value, (uint8_t)(value >> 8) };
    [data appendBytes:p length:2];
}

static inline void BTPut32(NSMutableData *data, uint32_t value)
{
    BTPut16(data, value & 0xffff);
    BTPut16(data, value >> 16);
}

static inline void BTSet32(NSMutableData *data, NSUInteger offset, uint32_t value)
{
    uint8_t p[4] = { (uint8_t)value, (uint8_t)(value >> 8), (uint8_t)(value >> 16), (uint8_t)(value >> 24) };
    [data replaceBytesInRange:NSMakeRange(offset, 4) withBytes:p];
}

static inline void BTSet16(NSMutableData *data, NSUInteger offset, uint32_t value)
{
    uint8_t p[2] = { (uint8_t)value, (uint8_t)(value >> 8) };
    [data replaceBytesInRange:NSMakeRange(offset, 2) withBytes:p];
}

static inline void BTAlign(NSMutableData *data)
{
    while ([data length] % 8 != 0)
    {
        [data increaseLengthBy:1];
    }
}

static inline uint32_t BTAddressOfEnd(NSMutableData *section)
{
    BTAlign(section);
    return kTestSectionAddress + (uint32_t)[section length];
}

static inline uint32_t BTPutName(NSMutableData *section, NSString *name)
{
    uint32_t address = BTAddressOfEnd(section);
    NSData *text = [name dataUsingEncoding:NSISOLatin1StringEncoding];
    [section appendData:text];
    [section increaseLengthBy:1];
    return address;
}

/* One entry of a version resource; children are already padded. */
static inline NSData *BTVersionEntry(NSString *key, NSData *value, uint32_t valueLength, BOOL isText,
                                     NSArray *children)
{
    NSMutableData *entry = [NSMutableData data];
    BTPut16(entry, 0);
    BTPut16(entry, valueLength);
    BTPut16(entry, isText ? 1 : 0);
    [entry appendData:[key dataUsingEncoding:NSUTF16LittleEndianStringEncoding]];
    BTPut16(entry, 0);
    while ([entry length] % 4 != 0)
    {
        [entry increaseLengthBy:1];
    }
    if (value != nil)
    {
        [entry appendData:value];
    }
    for (NSData *child in children)
    {
        while ([entry length] % 4 != 0)
        {
            [entry increaseLengthBy:1];
        }
        [entry appendData:child];
    }
    BTSet16(entry, 0, (uint32_t)[entry length]);
    return entry;
}

static inline NSData *BTVersionStringTable(NSString *language, NSDictionary *strings)
{
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *key in [[strings allKeys] sortedArrayUsingSelector:@selector(compare:)])
    {
        NSMutableData *text = [NSMutableData dataWithData:
            [[strings objectForKey:key] dataUsingEncoding:NSUTF16LittleEndianStringEncoding]];
        BTPut16(text, 0);
        [entries addObject:BTVersionEntry(key, text, (uint32_t)[text length] / 2, YES, nil)];
    }
    return BTVersionEntry(language, nil, 0, YES, entries);
}

/* tables: string tables made by BTVersionStringTable. */
static inline NSData *BTVersionResource(NSArray *tables)
{
    NSMutableData *fixed = [NSMutableData data];
    BTPut32(fixed, 0xfeef04bd);
    BTPut32(fixed, 0x10000);
    BTPut32(fixed, (3 << 16) | 14);
    BTPut32(fixed, (15 << 16) | 92);
    while ([fixed length] < 52)
    {
        BTPut32(fixed, 0);
    }
    return BTVersionEntry(@"VS_VERSION_INFO", fixed, 52, NO,
                          [NSArray arrayWithObject:BTVersionEntry(@"StringFileInfo", nil, 0, YES, tables)]);
}

/* resources: arrays of type, name, NSData; sorted by type, then by name. */
static inline uint32_t BTPutResources(NSMutableData *section, NSArray *resources)
{
    uint32_t root = BTAddressOfEnd(section);
    NSUInteger base = [section length];
    NSMutableArray *types = [NSMutableArray array];
    for (NSArray *resource in resources)
    {
        if (![types containsObject:[resource objectAtIndex:0]])
        {
            [types addObject:[resource objectAtIndex:0]];
        }
    }
    BTPut32(section, 0);
    BTPut32(section, 0);
    BTPut32(section, 0);
    BTPut16(section, 0);
    BTPut16(section, (uint32_t)[types count]);
    NSUInteger typeEntries = [section length];
    [section increaseLengthBy:[types count] * 8];
    for (NSUInteger t = 0; t < [types count]; t++)
    {
        NSMutableArray *ofType = [NSMutableArray array];
        for (NSArray *resource in resources)
        {
            if ([[resource objectAtIndex:0] isEqual:[types objectAtIndex:t]])
            {
                [ofType addObject:resource];
            }
        }
        BTSet32(section, typeEntries + t * 8, [[types objectAtIndex:t] unsignedIntValue]);
        BTSet32(section, typeEntries + t * 8 + 4, 0x80000000u | (uint32_t)([section length] - base));
        [section increaseLengthBy:12];
        BTPut16(section, 0);
        BTPut16(section, (uint32_t)[ofType count]);
        NSUInteger nameEntries = [section length];
        [section increaseLengthBy:[ofType count] * 8];
        for (NSUInteger n = 0; n < [ofType count]; n++)
        {
            NSArray *resource = [ofType objectAtIndex:n];
            BTSet32(section, nameEntries + n * 8, [[resource objectAtIndex:1] unsignedIntValue]);
            BTSet32(section, nameEntries + n * 8 + 4, 0x80000000u | (uint32_t)([section length] - base));
            [section increaseLengthBy:12];
            BTPut16(section, 0);
            BTPut16(section, 1);
            BTPut32(section, 0x409);
            BTPut32(section, (uint32_t)([section length] - base) + 4);
            NSData *content = [resource objectAtIndex:2];
            NSUInteger leaf = [section length];
            BTPut32(section, 0);
            BTPut32(section, (uint32_t)[content length]);
            BTPut32(section, 0);
            BTPut32(section, 0);
            BTSet32(section, leaf, BTAddressOfEnd(section));
            [section appendData:content];
            BTAlign(section);
        }
    }
    return root;
}

/*
 * Options: "machine", "subsystem", "characteristics" (numbers), "imports",
 * "unused" (listed without a function), "delayed", "delayedOld" (arrays of
 * names), "clr" (flags), "resources" (see above).
 */
static inline NSMutableData *BTTestPE(NSDictionary *options)
{
    uint32_t machine = 0x14c;
    if ([options objectForKey:@"machine"] != nil)
    {
        machine = [[options objectForKey:@"machine"] unsignedIntValue];
    }
    BOOL is64 = machine != 0x14c;
    uint32_t subsystem = 2;
    if ([options objectForKey:@"subsystem"] != nil)
    {
        subsystem = [[options objectForKey:@"subsystem"] unsignedIntValue];
    }
    uint32_t directories[16][2];
    memset(directories, 0, sizeof(directories));
    NSMutableData *section = [NSMutableData dataWithLength:8];

    NSArray *imports = [options objectForKey:@"imports"];
    NSArray *unused = [options objectForKey:@"unused"];
    if ([imports count] + [unused count] > 0)
    {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *name in [[NSArray arrayWithArray:imports] arrayByAddingObjectsFromArray:
                                [NSArray arrayWithArray:unused]])
        {
            uint32_t text = BTPutName(section, name);
            uint32_t thunks = BTAddressOfEnd(section);
            BTPut32(section, [imports containsObject:name] ? 0x1001 : 0);
            BTPut32(section, 0);
            BTPut32(section, 0);
            BTPut32(section, 0);
            [rows addObject:[NSArray arrayWithObjects:[NSNumber numberWithUnsignedInt:text],
                                     [NSNumber numberWithUnsignedInt:thunks], nil]];
        }
        directories[1][0] = BTAddressOfEnd(section);
        directories[1][1] = (uint32_t)([rows count] + 1) * 20;
        for (NSArray *row in rows)
        {
            uint32_t thunks = [[row objectAtIndex:1] unsignedIntValue];
            BTPut32(section, thunks);
            BTPut32(section, 0);
            BTPut32(section, 0);
            BTPut32(section, [[row objectAtIndex:0] unsignedIntValue]);
            BTPut32(section, thunks);
        }
        [section increaseLengthBy:20];
    }

    NSArray *delayed = [options objectForKey:@"delayed"];
    BOOL old = [options objectForKey:@"delayedOld"] != nil;
    if (old)
    {
        delayed = [options objectForKey:@"delayedOld"];
    }
    if ([delayed count] > 0)
    {
        NSMutableArray *texts = [NSMutableArray array];
        for (NSString *name in delayed)
        {
            [texts addObject:[NSNumber numberWithUnsignedInt:BTPutName(section, name)]];
        }
        directories[13][0] = BTAddressOfEnd(section);
        directories[13][1] = (uint32_t)([texts count] + 1) * 32;
        for (NSNumber *text in texts)
        {
            BTPut32(section, old ? 0 : 1);
            BTPut32(section, [text unsignedIntValue] + (old ? kTestImageBase : 0));
            [section increaseLengthBy:24];
        }
        [section increaseLengthBy:32];
    }

    if ([options objectForKey:@"clr"] != nil)
    {
        uint32_t metadata = BTAddressOfEnd(section);
        [section appendBytes:"BSJB" length:4];
        BTPut32(section, 0x10001);
        BTPut32(section, 0);
        BTPut32(section, 12);
        [section appendBytes:"v4.0.30319\0\0" length:12];
        directories[14][0] = BTAddressOfEnd(section);
        directories[14][1] = 72;
        BTPut32(section, 72);
        BTPut32(section, 0x50002);
        BTPut32(section, metadata);
        BTPut32(section, 28);
        BTPut32(section, [[options objectForKey:@"clr"] unsignedIntValue]);
        [section increaseLengthBy:52];
    }

    if ([options objectForKey:@"resources"] != nil)
    {
        directories[2][0] = BTPutResources(section, [options objectForKey:@"resources"]);
        directories[2][1] = 16;
    }
    BTAlign(section);

    NSMutableData *file = [NSMutableData dataWithLength:0x40];
    [file replaceBytesInRange:NSMakeRange(0, 2) withBytes:"MZ"];
    BTSet32(file, 0x3c, 0x40);
    [file appendBytes:"PE\0\0" length:4];
    BTPut16(file, machine);
    BTPut16(file, 1);
    BTPut32(file, 0);
    BTPut32(file, 0);
    BTPut32(file, 0);
    BTPut16(file, is64 ? 240 : 224);
    BTPut16(file, [[options objectForKey:@"characteristics"] unsignedIntValue] | 2);
    NSUInteger optional = [file length];
    [file increaseLengthBy:is64 ? 240 : 224];
    BTSet16(file, optional, is64 ? 0x20b : 0x10b);
    BTSet32(file, optional + (is64 ? 24 : 28), kTestImageBase);
    BTSet32(file, optional + 32, 0x1000);
    BTSet32(file, optional + 36, 0x200);
    BTSet32(file, optional + 56, 0x100000);
    BTSet32(file, optional + 60, kTestSectionOffset);
    BTSet16(file, optional + 68, subsystem);
    NSUInteger fixed = is64 ? 112 : 96;
    BTSet32(file, optional + fixed - 4, 16);
    for (NSUInteger i = 0; i < 16; i++)
    {
        BTSet32(file, optional + fixed + i * 8, directories[i][0]);
        BTSet32(file, optional + fixed + i * 8 + 4, directories[i][1]);
    }
    [file appendBytes:".data\0\0\0" length:8];
    BTPut32(file, (uint32_t)[section length]);
    BTPut32(file, kTestSectionAddress);
    BTPut32(file, (uint32_t)[section length]);
    BTPut32(file, kTestSectionOffset);
    [file increaseLengthBy:16];
    [file setLength:kTestSectionOffset];
    [file appendData:section];
    return file;
}
