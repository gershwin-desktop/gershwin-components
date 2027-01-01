/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUBootChoice.h"
#import "AUError.h"

#define SECTOR 2048

/* An ISO with a boot catalog in sector 19. Its default entry is BIOS; with
   a machine it also has a UEFI section whose boot image (sector 21) is a PE
   file for that machine. */
static NSData *ISOWithCatalog(BOOL recordIt, BOOL validSignature, BOOL validSum,
                              unsigned int machine)
{
    NSMutableData *iso = [NSMutableData dataWithLength:24 * SECTOR];
    unsigned char *b = [iso mutableBytes];
    if (recordIt) {
        unsigned char *record = b + 17 * SECTOR;
        record[0] = 0;
        memcpy(record + 1, "CD001", 5);
        record[6] = 1;
        memcpy(record + 7, "EL TORITO SPECIFICATION", 23);
        record[71] = 19;
    }
    unsigned char *catalog = b + 19 * SECTOR;
    catalog[0] = 1;
    catalog[30] = validSignature ? 0x55 : 0;
    catalog[31] = 0xAA;
    catalog[32] = 0x88;
    catalog[40] = 20;
    if (machine != 0) {
        catalog[64] = 0x91;
        catalog[65] = 0xEF;
        catalog[96] = 0x88;
        catalog[104] = 21;
        unsigned char *image = b + 21 * SECTOR;
        image[0] = 'M';
        image[1] = 'Z';
        image[0x3C] = 0x80;
        memcpy(image + 0x80, "PE\0\0", 4);
        image[0x84] = machine & 0xFF;
        image[0x85] = machine >> 8;
    }
    unsigned int sum = 0;
    for (int i = 0; i < 32; i += 2) {
        sum += catalog[i] | (catalog[i + 1] << 8);
    }
    unsigned int word = validSum ? (0x10000 - (sum & 0xFFFF)) & 0xFFFF : 0x1234;
    catalog[28] = word & 0xFF;
    catalog[29] = word >> 8;
    return iso;
}

static NSString *WriteISO(NSData *data, NSString *name)
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [data writeToFile:path atomically:NO];
    return path;
}

int main(void)
{
    @autoreleasepool {
        START_SET("boot choice")
        PASS_EQUAL([AUBootChoice bootFilePath], @"/boot/isoboot.default", "the boot file");
        PASS([AUBootChoice fileSize] == 512, "the boot file keeps 512 bytes");

        PASS([AUBootChoice pathFromTopOfVolumeForPath:@"/nonexistent/folder/image.iso"] == nil,
             "an image that is not there has no path");

        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [[NSProcessInfo processInfo] globallyUniqueString]];
        [[NSFileManager defaultManager] createDirectoryAtPath:folder
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *iso = [folder stringByAppendingPathComponent:@"test.iso"];
        [[NSData data] writeToFile:iso atomically:NO];
        NSString *expected = [AUBootChoice pathFromTopOfVolumeForPath:iso];

        NSError *error = nil;
        NSData *contents = [AUBootChoice fileContentsForImagePath:iso error:&error];
        PASS(contents != nil && error == nil, "a path that fits is accepted");
        PASS([contents length] == 512, "padded to 512 bytes");
        NSString *text = [[NSString alloc] initWithData:contents encoding:NSUTF8StringEncoding];
        NSRange break1 = [text rangeOfString:@"\n"];
        PASS(break1.location != NSNotFound, "the first line ends");
        PASS_EQUAL([text substringToIndex:break1.location], expected, "the first line is the path");
        PASS([[text substringFromIndex:break1.location] stringByTrimmingCharactersInSet:
                  [NSCharacterSet characterSetWithCharactersInString:@"\n"]].length == 0,
             "the rest is line breaks");

        NSString *tooLong = [@"/" stringByPaddingToLength:600 withString:@"x" startingAtIndex:0];
        PASS([AUBootChoice fileContentsForImagePath:[tooLong stringByAppendingString:@".iso"]
                                              error:&error] == nil
                 && [error code] == AUErrorBadPath,
             "a path too long for the file is refused");

        PASS(![AUBootChoice offersChoiceForImageAtPath:@"/nonexistent/image.AppImage"],
             "an AppImage is not offered the boot choice");

        PASS([AUBootChoice hasBootCatalogAtPath:WriteISO(ISOWithCatalog(YES, YES, YES, 0x8664),
                                                         @"bootable-test.iso")],
             "an ISO with a valid boot catalog is bootable");
        PASS(![AUBootChoice hasBootCatalogAtPath:WriteISO(ISOWithCatalog(NO, YES, YES, 0x8664),
                                                           @"no-record-test.iso")],
             "an ISO without a boot record is not");
        PASS(![AUBootChoice hasBootCatalogAtPath:WriteISO(ISOWithCatalog(YES, NO, YES, 0x8664),
                                                           @"no-key-test.iso")],
             "a catalog without the 55 AA key is not");
        PASS(![AUBootChoice hasBootCatalogAtPath:WriteISO(ISOWithCatalog(YES, YES, NO, 0x8664),
                                                           @"bad-sum-test.iso")],
             "a catalog whose words do not add up to zero is not");
        PASS_EQUAL([AUBootChoice machineOfBootImagesAtPath:WriteISO(ISOWithCatalog(YES, YES, YES, 0x8664),
                                                                    @"x86-test.iso")],
                   @"x86_64", "a UEFI boot image for x86-64 says x86_64");
        PASS_EQUAL([AUBootChoice machineOfBootImagesAtPath:WriteISO(ISOWithCatalog(YES, YES, YES, 0xAA64),
                                                                    @"arm-test.iso")],
                   @"aarch64", "a UEFI boot image for aarch64 says aarch64");
        PASS([AUBootChoice machineOfBootImagesAtPath:WriteISO(ISOWithCatalog(YES, YES, YES, 0),
                                                               @"bios-test.iso")] == nil,
             "a BIOS-only image names no machine");
        for (NSString *name in @[ @"x86-test.iso", @"arm-test.iso", @"bios-test.iso" ]) {
            [[NSFileManager defaultManager] removeItemAtPath:
                [NSTemporaryDirectory() stringByAppendingPathComponent:name] error:NULL];
        }
        PASS(![AUBootChoice hasBootCatalogAtPath:@"/nonexistent/image.iso"],
             "a missing file has no boot catalog");
        [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
        for (NSString *name in @[ @"bootable-test.iso", @"no-record-test.iso", @"no-key-test.iso",
                                  @"bad-sum-test.iso" ]) {
            [[NSFileManager defaultManager] removeItemAtPath:
                [NSTemporaryDirectory() stringByAppendingPathComponent:name] error:NULL];
        }
        END_SET("boot choice")
    }
    return 0;
}
