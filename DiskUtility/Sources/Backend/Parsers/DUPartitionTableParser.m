/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUPartitionTableParser.h"

NSString * const kDisklabelKeyTotalSectors = @"totalSectors";
NSString * const kDisklabelKeySectorSize = @"sectorSize";
NSString * const kDisklabelKeyPartitions = @"partitions";

NSString * const kDisklabelKeyLetter = @"letter";
NSString * const kDisklabelKeySizeBytes = @"sizeBytes";
NSString * const kDisklabelKeyOffsetBytes = @"offsetBytes";
NSString * const kDisklabelKeyFstype = @"fstype";
NSString * const kDisklabelKeyMountPoint = @"mountPoint";

// Filesystem display table; extended by adding entries here.
static NSDictionary<NSString *, NSString *> *sFilesystemTable = nil;

@implementation DUPartitionTableParser

+ (void)initialize
{
    if (self == [DUPartitionTableParser class]) {
        // Built in +initialize so creation happens exactly once under the
        // runtime's class-initialization lock; avoids lazy-init races
        // without resorting to libdispatch.
        sFilesystemTable = @{
            @"ext2": NSLocalizedString(@"Extended filesystem (ext2)", nil),
            @"ext3": NSLocalizedString(@"Extended filesystem (ext3)", nil),
            @"ext4": NSLocalizedString(@"Extended filesystem (ext4)", nil),
            @"vfat": @"FAT",
            @"fat": @"FAT",
            @"msdos": @"FAT",
            @"msdosfs": @"FAT",
            @"fat12": @"MS-DOS (FAT12)",
            @"fat16": @"MS-DOS (FAT16)",
            @"fat32": @"MS-DOS (FAT32)",
            @"ufs": @"UFS",
            @"zfs": @"ZFS",
            @"ntfs": @"NTFS",
            @"iso9660": @"ISO 9660",
            @"cd9660": @"ISO 9660",
            @"swap": NSLocalizedString(@"Swap", nil),
        };
    }
}

+ (NSString *)normalizeSchemeToken:(NSString *)token
{
    if (token == nil) {
        return nil;
    }
    NSMutableString *t = [[token stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]] mutableCopy];
    [t replaceOccurrencesOfString:@"_"
                        withString:@" "
                           options:NSLiteralSearch
                             range:NSMakeRange(0, [t length])];
    NSString *lower = [t lowercaseString];

    if ([lower containsString:@"guid"] || [lower isEqualToString:@"gpt"]) {
        return @"gpt";
    }
    if ([lower isEqualToString:@"guid partition table"] ||
        [lower containsString:@"guid"] || [lower isEqualToString:@"gpt"]) {
        return @"gpt";
    }
    if ([lower isEqualToString:@"mbr"] || [lower isEqualToString:@"dos"] ||
        [lower isEqualToString:@"msdos"]) {
        return @"mbr";
    }
    if ([lower isEqualToString:@"mac"] || [lower isEqualToString:@"apm"]) {
        // lsblk says "mac", gpart says "APM".
        return @"apm";
    }
    if ([lower containsString:@"disklabel"] || [lower isEqualToString:@"bsd"]) {
        return @"bsd";
    }
    return lower;
}

+ (NSString *)displayNameForScheme:(NSString *)scheme
{
    if (scheme == nil) {
        return nil;
    }
    NSString *token = [self normalizeSchemeToken:scheme];
    if ([token isEqual:@"gpt"]) {
        return NSLocalizedString(@"GUID Partition Table", nil);
    }
    if ([token isEqual:@"mbr"]) {
        return NSLocalizedString(@"Master Boot Record", nil);
    }
    if ([token isEqual:@"bsd"]) {
        return NSLocalizedString(@"BSD Disklabel", nil);
    }
    // Unknown scheme: surface the raw string so nothing is silently renamed.
    return [scheme stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (NSString *)filesystemDisplayName:(NSString *)fstype
{
    if (fstype == nil) {
        return @"-";
    }
    NSString *key = [fstype stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([key length] == 0) {
        return @"-";
    }
    NSString *display = sFilesystemTable[[key lowercaseString]];
    return display != nil ? display : key;
}

@end
