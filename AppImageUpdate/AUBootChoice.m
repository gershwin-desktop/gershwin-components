/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUBootChoice.h"
#import "AUError.h"
#import <sys/stat.h>
#import <sys/utsname.h>
#import <string.h>

static NSString *const BootFilePath = @"/boot/isoboot.default";
static const NSUInteger BootFileSize = 512;

/* ISO 9660 sectors are 2048 bytes. The volume descriptors start at sector 16,
   and the boot record, if any, is one of them. */
static const unsigned long long ISOSectorSize = 2048;
static const unsigned long long ISOFirstDescriptorSector = 16;
static const unsigned long long ISOLastDescriptorSector = 48;

/* The El Torito catalog: a validation entry, then section headers and section
   entries of 32 bytes each. */
static const unsigned char ElToritoSectionHeaderMore = 0x90;
static const unsigned char ElToritoSectionHeaderLast = 0x91;
static const unsigned char ElToritoBootable = 0x88;
static const unsigned char ElToritoPlatformEFI = 0xEF;
static const NSUInteger ElToritoEntrySize = 32;

/* The machine field of a PE file's COFF header, for the machines UEFI boots. */
static const unsigned int PEMachineX86_64 = 0x8664;
static const unsigned int PEMachineAArch64 = 0xAA64;

@implementation AUBootChoice

static NSData *readISOAt(NSFileHandle *file, unsigned long long offset, NSUInteger length)
{
    [file seekToFileOffset:offset];
    NSData *data = [file readDataOfLength:length];
    return [data length] == length ? data : nil;
}

static unsigned long long littleEndian32(const unsigned char *bytes)
{
    return (unsigned long long)bytes[0] | ((unsigned long long)bytes[1] << 8)
        | ((unsigned long long)bytes[2] << 16) | ((unsigned long long)bytes[3] << 24);
}

static unsigned int littleEndian16(const unsigned char *bytes)
{
    return bytes[0] | (bytes[1] << 8);
}

/* The sector of the El Torito boot catalog, 0 when the image has none. */
static unsigned long long bootCatalogSector(NSFileHandle *file)
{
    for (unsigned long long sector = ISOFirstDescriptorSector;
         sector < ISOLastDescriptorSector; sector++) {
        NSData *descriptor = readISOAt(file, sector * ISOSectorSize, ISOSectorSize);
        if (descriptor == nil) {
            return 0;
        }
        const unsigned char *bytes = [descriptor bytes];
        /* 255 ends the volume descriptors. */
        if (bytes[0] == 255) {
            return 0;
        }
        if (bytes[0] == 0 && memcmp(bytes + 1, "CD001", 5) == 0
            && memcmp(bytes + 7, "EL TORITO SPECIFICATION", 23) == 0) {
            return littleEndian32(bytes + 71);
        }
    }
    return 0;
}

/* The catalog's first sector, nil when the image has no catalog or it is damaged. */
static NSData *bootCatalog(NSFileHandle *file)
{
    unsigned long long sector = bootCatalogSector(file);
    NSData *catalog = sector != 0 ? readISOAt(file, sector * ISOSectorSize, ISOSectorSize) : nil;
    if (catalog == nil) {
        return nil;
    }
    /* The validation entry: header 1, key 0x55 0xAA, and its sixteen
       little-endian words add up to zero. */
    const unsigned char *bytes = [catalog bytes];
    if (bytes[0] != 1 || bytes[30] != 0x55 || bytes[31] != 0xAA) {
        return nil;
    }
    unsigned int sum = 0;
    for (NSUInteger i = 0; i < ElToritoEntrySize; i += 2) {
        sum += littleEndian16(bytes + i);
    }
    return (sum & 0xFFFF) == 0 ? catalog : nil;
}

/* The machine a PE file is built for, nil when it is not a PE file of one. */
static NSString *machineOfPEImage(NSFileHandle *file, unsigned long long sector)
{
    NSData *image = readISOAt(file, sector * ISOSectorSize, ISOSectorSize);
    if (image == nil) {
        return nil;
    }
    const unsigned char *bytes = [image bytes];
    if (bytes[0] != 'M' || bytes[1] != 'Z') {
        return nil;
    }
    unsigned long long header = littleEndian32(bytes + 0x3C);
    if (header + 6 > ISOSectorSize || memcmp(bytes + header, "PE\0\0", 4) != 0) {
        return nil;
    }
    switch (littleEndian16(bytes + header + 4)) {
    case PEMachineX86_64:
        return @"x86_64";
    case PEMachineAArch64:
        return @"aarch64";
    default:
        return nil;
    }
}

+ (NSString *)bootFilePath
{
    return BootFilePath;
}

+ (NSUInteger)fileSize
{
    return BootFileSize;
}

+ (BOOL)hasBootCatalogAtPath:(NSString *)path
{
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    BOOL found = file != nil && bootCatalog(file) != nil;
    [file closeFile];
    return found;
}

+ (NSString *)machineOfBootImagesAtPath:(NSString *)path
{
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *catalog = file != nil ? bootCatalog(file) : nil;
    if (catalog == nil) {
        [file closeFile];
        return nil;
    }
    /* The validation entry's platform applies to the default entry; every
       section header names the platform of the entries after it. */
    const unsigned char *bytes = [catalog bytes];
    unsigned char platform = bytes[1];
    NSString *machine = nil;
    for (NSUInteger entry = ElToritoEntrySize; entry + ElToritoEntrySize <= ISOSectorSize;
         entry += ElToritoEntrySize) {
        const unsigned char *item = bytes + entry;
        if (item[0] == ElToritoSectionHeaderMore || item[0] == ElToritoSectionHeaderLast) {
            platform = item[1];
            continue;
        }
        if (item[0] != ElToritoBootable || platform != ElToritoPlatformEFI) {
            continue;
        }
        NSString *found = machineOfPEImage(file, littleEndian32(item + 8));
        if (found == nil || (machine != nil && ![machine isEqualToString:found])) {
            [file closeFile];
            return nil;
        }
        machine = found;
    }
    [file closeFile];
    return machine;
}

+ (NSString *)runningMachine
{
    struct utsname system;
    if (uname(&system) != 0) {
        return nil;
    }
    /* FreeBSD reports the x86-64 machine as amd64. */
    NSString *machine = [NSString stringWithUTF8String:system.machine];
    if ([machine isEqualToString:@"amd64"]) {
        return @"x86_64";
    }
    if ([machine isEqualToString:@"arm64"]) {
        return @"aarch64";
    }
    return machine;
}

+ (BOOL)offersChoiceForImageAtPath:(NSString *)path
{
    if (![[[path pathExtension] lowercaseString] isEqualToString:@"iso"]) {
        return NO;
    }
    /* An image for another machine cannot be started here, and a disc
       without a boot catalog cannot start the computer at all. */
    NSString *machine = [self machineOfBootImagesAtPath:path];
    if (machine == nil || ![machine isEqualToString:[self runningMachine]]) {
        return NO;
    }
    if (![self hasBootCatalogAtPath:path]) {
        return NO;
    }
    struct stat image;
    struct stat boot;
    if (stat([path fileSystemRepresentation], &image) != 0
        || stat([BootFilePath fileSystemRepresentation], &boot) != 0) {
        return NO;
    }
    /* The loader finds the image only on the volume its boot file is on. */
    return image.st_dev == boot.st_dev;
}

+ (NSString *)pathFromTopOfVolumeForPath:(NSString *)path
{
    NSString *full = [path stringByStandardizingPath];
    NSString *directory = [full stringByDeletingLastPathComponent];
    struct stat volume;
    if (stat([directory fileSystemRepresentation], &volume) != 0) {
        return nil;
    }
    /* A partition boundary is where the device number changes going up. */
    for (;;) {
        NSString *parent = [directory stringByDeletingLastPathComponent];
        if ([parent isEqualToString:directory]) {
            break;
        }
        struct stat up;
        if (stat([parent fileSystemRepresentation], &up) != 0 || up.st_dev != volume.st_dev) {
            break;
        }
        directory = parent;
    }
    if ([directory isEqualToString:@"/"]) {
        return full;
    }
    return [full substringFromIndex:[directory length]];
}

+ (NSData *)fileContentsForImagePath:(NSString *)path error:(NSError **)error
{
    NSString *line = [self pathFromTopOfVolumeForPath:path];
    if (line == nil) {
        if (error != NULL) {
            *error = AUMakeError(AUErrorNotFound,
                                 NSLocalizedString(@"The image could not be found.", @""),
                                 path);
        }
        return nil;
    }
    NSData *bytes = [line dataUsingEncoding:NSUTF8StringEncoding];
    /* One byte of line break must follow the path, or it is not a line. */
    if ([bytes length] + 1 > BootFileSize || [line rangeOfString:@"\n"].location != NSNotFound) {
        if (error != NULL) {
            *error = AUMakeError(AUErrorBadPath,
                                 NSLocalizedString(@"The image has a path that cannot be used.", @""),
                                 NSLocalizedString(@"Move the image to a place with a shorter path.", @""));
        }
        return nil;
    }
    /* The file keeps its size so that the loader saves the choice it makes. */
    NSMutableData *data = [NSMutableData dataWithLength:BootFileSize];
    memset([data mutableBytes], '\n', BootFileSize);
    memcpy([data mutableBytes], [bytes bytes], [bytes length]);
    return data;
}

@end
