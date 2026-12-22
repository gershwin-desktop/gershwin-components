/* t_IconFile.m - the icons a program names for its documents: icon files,
   programs with several icons, 16-bit icon libraries, and damaged files.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "BTTestIcons.h"
#import "Testing.h"
#import "BTIconFile.h"

#include <zlib.h>

static NSArray *colors(void)
{
    return @[@0xff0000, @0x00ff00, @0x0000ff];
}

static uint32_t bigEndian(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

/* The side of a PNG file and the color of its first pixel. */
static BOOL isPNG(NSData *png, uint32_t side, uint32_t color)
{
    if ([png length] < 57) {
        return NO;
    }
    const uint8_t *p = [png bytes];
    uint8_t rows[8 * (8 * 4 + 1)];
    uLongf length = sizeof(rows);
    return bigEndian(p + 16) == side && bigEndian(p + 20) == side
        && uncompress(rows, &length, p + 41, bigEndian(p + 33)) == Z_OK
        && bigEndian(rows + 1) == ((color << 8) | 0xff);
}

static uint32_t randomState = 20261222;

static uint32_t randomBelow(uint32_t limit)
{
    randomState ^= randomState << 13;
    randomState ^= randomState >> 17;
    randomState ^= randomState << 5;
    return randomState % limit;
}

static BOOL survivesDamage(NSData *whole)
{
    BOOL sane = YES;
    for (uint32_t length = 0; length <= [whole length]; length++) {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        [BTIconFile PNGDataOfIcon:0 inData:[whole subdataWithRange:NSMakeRange(0, length)]];
        [inner release];
    }
    for (int i = 0; i < 5000; i++) {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        NSMutableData *data = [NSMutableData dataWithData:whole];
        uint8_t *bytes = [data mutableBytes];
        for (uint32_t n = 1 + randomBelow(8); n > 0; n--) {
            /* Half of them in the headers and tables, where they matter most. */
            uint32_t limit = randomBelow(2) == 0 ? 256 : (uint32_t)[data length];
            bytes[randomBelow(limit)] = (uint8_t)(randomBelow(3) == 0 ? 0xff : randomBelow(256));
        }
        NSData *png = [BTIconFile PNGDataOfIcon:(int)randomBelow(20) - 10 inData:data];
        sane = sane && [png length] < 8 * 1024 * 1024;
        [inner release];
    }
    return sane;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("Icon file")
        NSArray *pictures = @[@[@4, testPicture(4, 0xff0000)], @[@8, testPicture(8, 0x00ff00)]];
        NSData *file = testIconFile(pictures);
        PASS(isPNG([BTIconFile PNGDataOfIcon:0 inData:file], 8, 0x00ff00), "the largest picture is taken");
        PASS(isPNG([BTIconFile PNGDataOfIcon:-101 inData:file], 8, 0x00ff00), "whatever the index");
        NSData *png = [BTIconFile PNGDataOfIcon:0 inData:file];
        file = testIconFile(@[@[@4, testPicture(4, 0xff0000)], @[@0, png]]);
        PASS_EQUAL([BTIconFile PNGDataOfIcon:0 inData:file], png, "a PNG picture is taken as it is");
        NSMutableData *damaged = testIconFile(pictures);
        BTSet32(damaged, 6 + 16 + 12, 0xfffffff0u);
        PASS(isPNG([BTIconFile PNGDataOfIcon:0 inData:damaged], 4, 0xff0000),
             "a picture outside the file gives way to the next one");
        damaged = testIconFile(pictures);
        BTSet16(damaged, 4, 0xffff);
        PASS([BTIconFile PNGDataOfIcon:0 inData:damaged] != nil, "more pictures claimed than there are");
        PASS([BTIconFile PNGDataOfIcon:0 inData:[NSData data]] == nil
             && [BTIconFile PNGDataOfIcon:0 inData:[@"no icon at all" dataUsingEncoding:NSUTF8StringEncoding]] == nil,
             "no icon file");
    END_SET("Icon file")

    START_SET("Programs and libraries")
        NSArray *files = @[testProgramWithIcons(colors()), testIconLibrary(colors())];
        for (NSData *file in files) {
            const char *kind = file == [files objectAtIndex:0] ? "program" : "16-bit library";
            PASS(isPNG([BTIconFile PNGDataOfIcon:0 inData:file], 4, 0xff0000), "%s: the first icon", kind);
            PASS(isPNG([BTIconFile PNGDataOfIcon:2 inData:file], 4, 0x0000ff), "%s: the third", kind);
            PASS(isPNG([BTIconFile PNGDataOfIcon:-8 inData:file], 4, 0x00ff00), "%s: by its number", kind);
            PASS([BTIconFile PNGDataOfIcon:3 inData:file] == nil && [BTIconFile PNGDataOfIcon:-1 inData:file] == nil
                 && [BTIconFile PNGDataOfIcon:INT_MIN inData:file] == nil
                 && [BTIconFile PNGDataOfIcon:INT_MAX inData:file] == nil, "%s: one it does not have", kind);
        }
    END_SET("Programs and libraries")

    START_SET("Files")
        NSString *root = newTestFolder();
        NSString *path = [root stringByAppendingPathComponent:@"p.exe"];
        [testProgramWithIcons(colors()) writeToFile:path atomically:YES];
        PASS(isPNG([BTIconFile PNGDataOfIcon:1 inFile:path], 4, 0x00ff00), "read from a file");
        PASS([BTIconFile PNGDataOfIcon:0 inFile:root] == nil
             && [BTIconFile PNGDataOfIcon:0 inFile:[root stringByAppendingPathComponent:@"none"]] == nil
             && [BTIconFile PNGDataOfIcon:0 inFile:putFile(root, @"empty.ico", @"")] == nil,
             "a folder, no file and an empty one have none");
        NSString *pipe = [root stringByAppendingPathComponent:@"pipe.ico"];
        PASS(mkfifo([pipe fileSystemRepresentation], 0600) == 0
             && [BTIconFile PNGDataOfIcon:0 inFile:pipe] == nil, "a pipe is not waited for");
        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    END_SET("Files")

    START_SET("Damaged files")
        PASS(survivesDamage(testIconFile(@[@[@4, testPicture(4, 1)], @[@8, testPicture(8, 2)]])), "icon file");
        PASS(survivesDamage(testProgramWithIcons(colors())), "program");
        PASS(survivesDamage(testIconLibrary(colors())), "16-bit library");
    END_SET("Damaged files")

    [pool release];
    return 0;
}
