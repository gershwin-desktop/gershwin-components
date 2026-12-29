/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTProgramFile.h"
#import "BTTestPE.h"
#include <zlib.h>

static NSNumber *N(uint32_t value)
{
    return [NSNumber numberWithUnsignedInt:value];
}

static NSDictionary *Options(id first, ...)
{
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    va_list args;
    va_start(args, first);
    for (id key = first; key != nil; key = va_arg(args, id))
    {
        [options setObject:va_arg(args, id) forKey:key];
    }
    va_end(args);
    return options;
}

static BTProgramFile *Program(NSDictionary *options)
{
    NSError *error = nil;
    BTProgramFile *file = [BTProgramFile programFileWithData:BTTestPE(options) error:&error];
    if (file == nil)
    {
        NSLog(@"%@", error);
    }
    return file;
}

/* A 2x2 bitmap: bottom line red and green, top line blue and white. */
static NSData *Bitmap(uint32_t bits, BOOL alpha)
{
    static const uint8_t colors[4][3] = { { 0, 0, 255 }, { 0, 255, 0 }, { 255, 0, 0 }, { 255, 255, 255 } };
    NSMutableData *data = [NSMutableData data];
    BTPut32(data, 40);
    BTPut32(data, 2);
    BTPut32(data, 4);
    BTPut16(data, 1);
    BTPut16(data, bits);
    BTPut32(data, 0);
    BTPut32(data, 0);
    BTPut32(data, 0);
    BTPut32(data, 0);
    BTPut32(data, 0);
    BTPut32(data, 0);
    if (bits <= 8)
    {
        for (uint32_t i = 0; i < (1u << bits); i++)
        {
            const uint8_t *c = colors[bits == 1 ? i * 3 : i % 4];
            uint8_t entry[4] = { c[0], c[1], c[2], 0 };
            [data appendBytes:entry length:4];
        }
    }
    for (int y = 0; y < 2; y++)
    {
        uint8_t line[8] = { 0 };
        for (int x = 0; x < 2; x++)
        {
            int index = y * 2 + x;
            switch (bits)
            {
                case 1:
                    line[0] |= (uint8_t)((x == 1 ? 1 : 0) << (7 - x));
                    break;
                case 4:
                    line[0] |= (uint8_t)(index << (x == 0 ? 4 : 0));
                    break;
                case 8:
                    line[x] = (uint8_t)index;
                    break;
                default:
                    memcpy(line + x * (bits / 8), colors[index], 3);
                    if (alpha)
                    {
                        line[x * 4 + 3] = (uint8_t)(index == 0 ? 128 : 255);
                    }
                    break;
            }
        }
        [data appendBytes:line length:bits > 16 ? 8 : 4];
    }
    /* The mask hides the pixel at the top left. */
    uint8_t mask[8] = { 0, 0, 0, 0, 0x80, 0, 0, 0 };
    [data appendBytes:mask length:8];
    return data;
}

static NSData *Group(NSArray *images)
{
    NSMutableData *data = [NSMutableData data];
    BTPut16(data, 0);
    BTPut16(data, 1);
    BTPut16(data, (uint32_t)[images count]);
    for (NSArray *image in images)
    {
        uint8_t side = (uint8_t)[[image objectAtIndex:0] unsignedIntValue];
        uint8_t head[4] = { side, side, 0, 0 };
        [data appendBytes:head length:4];
        BTPut16(data, 1);
        BTPut16(data, [[image objectAtIndex:1] unsignedIntValue]);
        BTPut32(data, 0);
        BTPut16(data, [[image objectAtIndex:2] unsignedIntValue]);
    }
    return data;
}

static NSArray *R(uint32_t type, uint32_t name, NSData *data)
{
    return [NSArray arrayWithObjects:N(type), N(name), data, nil];
}

static BTProgramFile *ProgramWithBitmap(NSData *bitmap, uint32_t bits)
{
    NSArray *group = [NSArray arrayWithObject:[NSArray arrayWithObjects:N(2), N(bits), N(1), nil]];
    return Program(Options(@"resources",
                           [NSArray arrayWithObjects:R(3, 1, bitmap), R(14, 1, Group(group)), nil], nil));
}

static uint32_t BE(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

/* The pixels of a PNG this class wrote, as RGBA lines without filter bytes. */
static NSData *Pixels(NSData *png, uint32_t *width, uint32_t *height)
{
    const uint8_t *p = [png bytes];
    *width = BE(p + 16);
    *height = BE(p + 20);
    uint32_t size = BE(p + 33);
    uLongf length = (*width * 4 + 1) * *height;
    NSMutableData *rows = [NSMutableData dataWithLength:length];
    if (uncompress([rows mutableBytes], &length, p + 41, size) != Z_OK)
    {
        return nil;
    }
    NSMutableData *pixels = [NSMutableData data];
    for (uint32_t y = 0; y < *height; y++)
    {
        [pixels appendBytes:(const uint8_t *)[rows bytes] + y * (*width * 4 + 1) + 1 length:*width * 4];
    }
    return pixels;
}

static BOOL HasPixels(BTProgramFile *file, const uint8_t *expected)
{
    uint32_t width;
    uint32_t height;
    NSData *png = [file iconPNGData];
    if (png == nil)
    {
        return NO;
    }
    NSData *pixels = Pixels(png, &width, &height);
    return width == 2 && height == 2 && [pixels length] == 16 && memcmp([pixels bytes], expected, 16) == 0;
}

static NSArray *L(NSString *names)
{
    return [names componentsSeparatedByString:@" "];
}

static uint32_t randomState = 20261222;

static uint32_t Random(uint32_t limit)
{
    randomState ^= randomState << 13;
    randomState ^= randomState >> 17;
    randomState ^= randomState << 5;
    return randomState % limit;
}

static NSDictionary *EverythingOptions(void)
{
    NSData *version = BTVersionResource([NSArray arrayWithObject:
        BTVersionStringTable(@"040904b0", Options(@"ProductName", @"Everything", nil))]);
    NSArray *group = [NSArray arrayWithObjects:
        [NSArray arrayWithObjects:N(2), N(8), N(1), nil],
        [NSArray arrayWithObjects:N(2), N(32), N(2), nil], nil];
    NSData *manifest = [@"<requestedExecutionLevel level=\"requireAdministrator\"/>"
        dataUsingEncoding:NSUTF8StringEncoding];
    return Options(@"imports", L(@"kernel32.dll user32.dll msvbvm60.dll"),
                   @"delayed", L(@"wininet.dll comdlg32.ocx"),
                   @"clr", N(3),
                   @"resources", [NSArray arrayWithObjects:
                       R(3, 1, Bitmap(8, NO)), R(3, 2, Bitmap(32, YES)), R(14, 7, Group(group)),
                       R(16, 1, version), R(24, 1, manifest), nil], nil);
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("Kind of program")
        BTProgramFile *file = Program(Options(nil));
        PASS([file architecture] == BTArchitectureX86, "a 32-bit program");
        PASS([file kind] == BTProgramKindWindowed, "with windows");
        PASS(![file isDotNet] && ![file isDamaged], "neither .NET nor damaged");
        file = Program(Options(@"machine", N(0x8664), @"subsystem", N(3), nil));
        PASS([file architecture] == BTArchitectureX86_64 && [file kind] == BTProgramKindConsole,
             "a 64-bit console program");
        file = Program(Options(@"machine", N(0xaa64), @"characteristics", N(0x2000), nil));
        PASS([file architecture] == BTArchitectureARM64 && [file kind] == BTProgramKindLibrary,
             "an ARM64 library");
        file = Program(Options(@"subsystem", N(1), @"characteristics", N(0x2000), nil));
        PASS([file kind] == BTProgramKindDriver, "a driver, even when it is built as a library");
        PASS_EQUAL(BTArchitectureName(BTArchitectureX86_64), @"x86_64", "architectures have names");
    END_SET("Kind of program")

    START_SET("Imported names")
        BTProgramFile *file = Program(Options(@"imports", L(@"KERNEL32.dll MSVBVM60.DLL kernel32.DLL winspool.drv noext"), nil));
        PASS_EQUAL([file importedNames], L(@"kernel32.dll msvbvm60.dll winspool.drv noext.dll"),
                   "lower case, each once, with extension");
        PASS([[file delayedNames] count] == 0, "nothing is delayed");
        file = Program(Options(@"imports", L(@"a.dll"), @"unused", L(@"b.dll"), nil));
        PASS_EQUAL([file importedNames], L(@"a.dll"), "a library without a used function is left out, as the loader does");
        file = Program(Options(@"machine", N(0x8664), @"imports", L(@"a.dll"), @"delayed", L(@"B.dll c.ocx"), nil));
        PASS_EQUAL([file importedNames], L(@"a.dll"), "64-bit imports");
        PASS_EQUAL([file delayedNames], L(@"b.dll c.ocx"), "delayed ones, relative addresses");
        file = Program(Options(@"delayedOld", L(@"old.dll older.dll"), nil));
        PASS_EQUAL([file delayedNames], L(@"old.dll older.dll"), "delayed ones, the full addresses of old compilers");
        PASS(![file isDamaged], "both forms are complete");
        NSMutableData *basic = BTTestPE(Options(@"imports", L(@"MSVBVM60.DLL"), nil));
        const char names[] = "Common.ListView\0COMMON.OCX\0C:\\tools\\Grid32.ocx\0common.ocx\0.ocx\0note.ocxs\0last_one.ocx";
        [basic appendBytes:names length:sizeof(names) - 1];
        PASS_EQUAL([[BTProgramFile programFileWithData:basic error:NULL] importedNames], L(@"msvbvm60.dll common.ocx grid32.ocx last_one.ocx"),
                   "a program in Visual Basic needs the controls it names");
        NSMutableData *other = BTTestPE(Options(@"imports", L(@"user32.dll"), nil));
        [other appendBytes:names length:sizeof(names) - 1];
        PASS_EQUAL([[BTProgramFile programFileWithData:other error:NULL] importedNames], L(@"user32.dll"), "in any other program a name is only a text");
    END_SET("Imported names")

    START_SET(".NET")
        BTProgramFile *file = Program(Options(@"clr", N(1), nil));
        PASS([file isDotNet] && [file isILOnly] && ![file requires32Bit], "runs as 32 or 64 bit");
        PASS_EQUAL([file runtimeVersion], @"v4.0.30319", "says which runtime it was made for");
        file = Program(Options(@"clr", N(3), nil));
        PASS([file requires32Bit] && ![file prefers32Bit], "32 bit required");
        file = Program(Options(@"clr", N(0x20003), nil));
        PASS([file prefers32Bit], "32 bit preferred");
        file = Program(Options(@"clr", N(0), nil));
        PASS([file isDotNet] && ![file isILOnly], "mixed with machine code");
    END_SET(".NET")

    START_SET("Version")
        NSData *german = BTVersionStringTable(@"040704b0", Options(@"ProductName", @"Beispiel", nil));
        NSData *english = BTVersionStringTable(@"040904B0",
            Options(@"ProductName", @"Example  ", @"CompanyName", @"M\u00fcller & Co", @"FileDescription", @"An example",
                    @"ProductVersion", @"3.14", @"FileVersion", @"3.14 beta", @"LegalCopyright", @"", nil));
        BTProgramFile *file = Program(Options(@"resources", [NSArray arrayWithObject:
            R(16, 1, BTVersionResource([NSArray arrayWithObjects:german, english, nil]))], nil));
        PASS_EQUAL([file productName], @"Example", "English is preferred, spaces at the end removed");
        PASS_EQUAL([file companyName], @"M\u00fcller & Co", "company");
        PASS_EQUAL([file fileDescription], @"An example", "description");
        PASS_EQUAL([file productVersion], @"3.14", "product version");
        PASS_EQUAL([file fileVersion], @"3.14 beta", "file version");
        PASS_EQUAL([file numericFileVersion], @"3.14.15.92", "numeric version");
        PASS([[file versionStrings] objectForKey:@"LegalCopyright"] == nil, "empty strings are left out");
        file = Program(Options(@"resources", [NSArray arrayWithObject:
            R(16, 1, BTVersionResource([NSArray arrayWithObject:german]))], nil));
        PASS_EQUAL([file productName], @"Beispiel", "another language when there is no English");
        file = Program(Options(nil));
        PASS([file productName] == nil && [[file versionStrings] count] == 0, "no version resource");
    END_SET("Version")

    START_SET("Execution level")
        NSString *xml = @"<security><requestedPrivileges><requestedExecutionLevel level='requireAdministrator' uiAccess='false'/>";
        BTProgramFile *file = Program(Options(@"resources",
            [NSArray arrayWithObject:R(24, 1, [xml dataUsingEncoding:NSUTF8StringEncoding])], nil));
        PASS_EQUAL([file executionLevel], @"requireAdministrator", "read from the manifest");
        file = Program(Options(@"resources",
            [NSArray arrayWithObject:R(24, 1, [@"<assembly/>" dataUsingEncoding:NSUTF8StringEncoding])], nil));
        PASS([file executionLevel] == nil, "a manifest may not ask for one");
    END_SET("Execution level")

    START_SET("Icon")
        /* Top line first; its left pixel is hidden by the mask. */
        const uint8_t full[16] = { 0, 0, 255, 0, 255, 255, 255, 255, 255, 0, 0, 255, 0, 255, 0, 255 };
        const uint8_t mono[16] = { 255, 0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 255, 255, 255, 255, 255 };
        const uint8_t soft[16] = { 0, 0, 255, 255, 255, 255, 255, 255, 255, 0, 0, 128, 0, 255, 0, 255 };
        PASS(HasPixels(ProgramWithBitmap(Bitmap(1, NO), 1), mono), "1 bit");
        PASS(HasPixels(ProgramWithBitmap(Bitmap(4, NO), 4), full), "4 bit");
        PASS(HasPixels(ProgramWithBitmap(Bitmap(8, NO), 8), full), "8 bit");
        PASS(HasPixels(ProgramWithBitmap(Bitmap(24, NO), 24), full), "24 bit");
        PASS(HasPixels(ProgramWithBitmap(Bitmap(32, NO), 32), full), "32 bit without transparency uses the mask");
        PASS(HasPixels(ProgramWithBitmap(Bitmap(32, YES), 32), soft), "32 bit with its own transparency ignores the mask");

        NSData *png = [ProgramWithBitmap(Bitmap(32, YES), 32) iconPNGData];
        NSArray *group = [NSArray arrayWithObjects:
            [NSArray arrayWithObjects:N(2), N(4), N(1), nil],
            [NSArray arrayWithObjects:N(0), N(32), N(2), nil],
            [NSArray arrayWithObjects:N(2), N(32), N(3), nil], nil];
        NSArray *resources = [NSArray arrayWithObjects:R(3, 1, Bitmap(4, NO)), R(3, 2, png),
                                      R(3, 3, Bitmap(32, NO)), R(14, 9, Group(group)), nil];
        PASS_EQUAL([Program(Options(@"resources", resources, nil)) iconPNGData], png,
                   "the largest picture wins, and a PNG is taken as it is");
        NSMutableData *broken = [NSMutableData dataWithData:png];
        ((uint8_t *)[broken mutableBytes])[45] ^= 0xff;
        resources = [NSArray arrayWithObjects:R(3, 1, Bitmap(4, NO)), R(3, 2, broken),
                             R(3, 3, Bitmap(32, NO)), R(14, 9, Group(group)), nil];
        PASS(HasPixels(Program(Options(@"resources", resources, nil)), full),
             "a damaged picture gives way to the next one with the most colors");
        PASS([Program(Options(nil)) iconPNGData] == nil, "a program without icon has none");
    END_SET("Icon")

    START_SET("Files")
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_BTProgramFile-%d.exe", [[NSProcessInfo processInfo] processIdentifier]]];
        [BTTestPE(EverythingOptions()) writeToFile:path atomically:NO];
        NSError *error = nil;
        BTProgramFile *file = [BTProgramFile programFileWithPath:path error:&error];
        PASS_EQUAL([file path], path, "read from disk");
        PASS_EQUAL([file productName], @"Everything", "with its version");
        PASS_EQUAL([file delayedNames], L(@"wininet.dll comdlg32.ocx"), "and names");
        PASS([[file iconPNGData] length] > 0, "the icon is read afterwards");
        [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
        PASS([file iconPNGData] == nil, "no icon once the file is gone");
        PASS([BTProgramFile programFileWithPath:path error:&error] == nil
             && [error code] == BTProgramFileErrorCannotRead, "a missing file is an error");
        PASS([BTProgramFile programFileWithPath:NSTemporaryDirectory() error:&error] == nil
             && [error code] == BTProgramFileErrorNotAProgram, "so is a folder");
    END_SET("Files")

    START_SET("Not a program")
        NSError *error = nil;
        PASS([BTProgramFile programFileWithData:[NSData data] error:&error] == nil
             && [error code] == BTProgramFileErrorNotAProgram, "an empty file");
        PASS([BTProgramFile programFileWithData:[@"#!/bin/sh\n" dataUsingEncoding:NSASCIIStringEncoding]
                                          error:NULL] == nil, "a script, without asking for the error");
        NSMutableData *data = BTTestPE(Options(nil));
        [data replaceBytesInRange:NSMakeRange(0x40, 2) withBytes:"NE"];
        PASS([BTProgramFile programFileWithData:data error:&error] == nil
             && [error code] == BTProgramFileErrorSixteenBit, "a 16-bit program is named as one");
        data = BTTestPE(Options(nil));
        [data setLength:0x60];
        PASS([BTProgramFile programFileWithData:data error:&error] == nil
             && [error code] == BTProgramFileErrorDamaged, "a file that ends in its headers is damaged");
        data = BTTestPE(Options(@"imports", L(@"a.dll b.dll"), nil));
        [data setLength:kTestSectionOffset + 16];
        BTProgramFile *file = [BTProgramFile programFileWithData:data error:&error];
        PASS(file != nil && [file isDamaged], "one that ends later says so and keeps what was readable");
    END_SET("Not a program")

    START_SET("Resource folders that contain themselves")
        NSMutableData *data = BTTestPE(EverythingOptions());
        const uint8_t *p = [data bytes];
        uint32_t optional = 0x40 + 24;
        uint32_t resources = p[optional + 96 + 16] | (p[optional + 96 + 17] << 8);
        uint32_t root = resources - kTestSectionAddress + kTestSectionOffset;
        for (uint32_t i = 0; i < 4; i++)
        {
            BTSet32(data, root + 16 + i * 8 + 4, 0x80000000u);
        }
        BTProgramFile *file = [BTProgramFile programFileWithData:data error:NULL];
        PASS(file != nil && [file iconPNGData] == nil && [file productName] == nil, "end the search");
    END_SET("Resource folders that contain themselves")

    START_SET("Damaged files")
        NSData *whole = BTTestPE(EverythingOptions());
        NSMutableDictionary *options64 = [NSMutableDictionary dictionaryWithDictionary:EverythingOptions()];
        [options64 setObject:N(0x8664) forKey:@"machine"];
        NSData *whole64 = BTTestPE(options64);
        unsigned readable = 0;
        unsigned refused = 0;
        BOOL sane = YES;
        for (int round = 0; round < 20000; round++)
        {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            NSMutableData *data = [NSMutableData dataWithData:round % 2 ? whole : whole64];
            uint32_t length = (uint32_t)[data length];
            uint8_t *bytes = [data mutableBytes];
            uint32_t flips = 1 + Random(12);
            for (uint32_t i = 0; i < flips; i++)
            {
                /* Half of the damage goes to the headers, where it matters. */
                uint32_t at = Random(2) ? Random(0x1a0) : Random(length);
                bytes[at] = (uint8_t)(Random(3) == 0 ? 0xff : Random(256));
            }
            if (Random(4) == 0)
            {
                [data setLength:Random(length)];
            }
            NSError *error = nil;
            BTProgramFile *file = [BTProgramFile programFileWithData:data error:&error];
            if (file == nil)
            {
                refused++;
                sane = sane && [error localizedDescription] != nil;
            }
            else
            {
                readable++;
                NSData *png = [file iconPNGData];
                sane = sane && [[file importedNames] count] <= 4096 && [png length] < 8 * 1024 * 1024
                    && [[file versionStrings] count] <= 512;
            }
            [inner release];
        }
        for (uint32_t length = 0; length < [whole length]; length++)
        {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            [[BTProgramFile programFileWithData:[whole subdataWithRange:NSMakeRange(0, length)] error:NULL] iconPNGData];
            [inner release];
        }
        PASS(sane, "20000 damaged files give bounded answers or an error");
        PASS(readable > 1000 && refused > 1000, "and both happen often (%u, %u)", readable, refused);
        PASS(YES, "every possible truncation is survived");
    END_SET("Damaged files")

    [pool release];
    return 0;
}
