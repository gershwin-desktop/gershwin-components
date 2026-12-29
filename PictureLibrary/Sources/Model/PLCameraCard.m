/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLCameraCard.h"
#include <stdio.h>
#include <unistd.h>
#include <sys/stat.h>
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
#include <sys/param.h>
#include <sys/ucred.h>
#include <sys/mount.h>
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs: getmntinfo() fills struct statvfs,
 * which has the same f_mntonname, f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#define PL_HAS_GETMNTINFO 1
#endif

@implementation PLMount
@end

@implementation PLCameraCard

- (instancetype)initWithMountPoint:(NSString *)mountPoint device:(NSString *)device dcim:(NSString *)dcim
{
    self = [super init];
    if (self) {
        _mountPoint = [mountPoint copy];
        _device = [device copy];
        _dcimPath = [dcim copy];
        _name = [[mountPoint lastPathComponent] copy];
    }
    return self;
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[PLCameraCard class]]) {
        return NO;
    }
    PLCameraCard *card = other;
    return [_mountPoint isEqual:card.mountPoint] && [_dcimPath isEqual:card.dcimPath]
        && (_device == card.device || [_device isEqual:card.device])
        && (_stamp == card.stamp || [_stamp isEqual:card.stamp]);
}

- (NSUInteger)hash
{
    return [_mountPoint hash];
}

@end

/// A field of the mount table with its octal escapes (\040 for a space)
/// undone; the kernel writes names that way so fields stay apart.
static NSString *unescapeField(NSString *field)
{
    if ([field rangeOfString:@"\\"].location == NSNotFound) {
        return field;
    }
    NSData *utf8 = [field dataUsingEncoding:NSUTF8StringEncoding];
    const char *in = [utf8 bytes];
    NSUInteger length = [utf8 length];
    NSMutableData *out = [NSMutableData dataWithCapacity:length];
    NSUInteger i = 0;
    while (i < length) {
        char c = in[i];
        if (c == '\\' && i + 3 < length && in[i + 1] >= '0' && in[i + 1] <= '3'
            && in[i + 2] >= '0' && in[i + 2] <= '7' && in[i + 3] >= '0' && in[i + 3] <= '7') {
            c = (char)(((in[i + 1] - '0') << 6) | ((in[i + 2] - '0') << 3) | (in[i + 3] - '0'));
            i += 4;
        } else {
            i++;
        }
        [out appendBytes:&c length:1];
    }
    return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: field;
}

/// The file systems cards and cameras mounted as folders come with.
static BOOL isCardType(NSString *type)
{
    static NSSet *types;
    if (types == nil) {
        types = [NSSet setWithObjects:@"vfat", @"msdos", @"msdosfs", @"exfat", @"ntfs", @"ntfs3", @"fuseblk",
                                      @"fuse.gphotofs", @"fuse.gphoto2fs", @"fuse.jmtpfs", @"fuse.simple-mtpfs",
                                      @"fuse.go-mtpfs", @"fusefs", @"fusefs.exfat", @"udf", nil];
    }
    return type != nil && [types containsObject:[type lowercaseString]];
}

static BOOL isInsideRoots(NSString *path, NSArray *roots)
{
    for (NSString *root in roots) {
        NSString *standard = [root stringByStandardizingPath];
        if ([path isEqual:standard] || [path hasPrefix:[standard stringByAppendingString:@"/"]]) {
            return YES;
        }
    }
    return NO;
}

/// The DCIM folder directly in PATH, in whatever case the camera wrote it.
static NSString *dcimFolderIn(NSString *path)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:path error:NULL]) {
        if ([name caseInsensitiveCompare:@"DCIM"] != NSOrderedSame) {
            continue;
        }
        NSString *dcim = [path stringByAppendingPathComponent:name];
        BOOL folder = NO;
        if ([fm fileExistsAtPath:dcim isDirectory:&folder] && folder) {
            return dcim;
        }
    }
    return nil;
}

@implementation PLCardDetector

+ (NSArray *)mountsFromMountTable:(NSString *)text
{
    NSMutableArray *mounts = [NSMutableArray array];
    NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSMutableArray *fields = [NSMutableArray array];
        for (NSString *f in [line componentsSeparatedByCharactersInSet:space]) {
            if ([f length] > 0) {
                [fields addObject:f];
            }
        }
        if ([fields count] < 3 || [fields[0] hasPrefix:@"#"]) {
            continue;
        }
        PLMount *m = [[PLMount alloc] init];
        m.device = unescapeField(fields[0]);
        m.mountPoint = unescapeField(fields[1]);
        m.type = fields[2];
        [mounts addObject:m];
    }
    return mounts;
}

+ (NSArray *)mountRootsForUser:(NSString *)user
{
    NSMutableArray *roots = [NSMutableArray array];
    if ([user length] > 0) {
        [roots addObject:[@"/media" stringByAppendingPathComponent:user]];
        [roots addObject:[@"/run/media" stringByAppendingPathComponent:user]];
    }
    [roots addObject:@"/media"];
    [roots addObject:@"/mnt"];
    return roots;
}

+ (NSArray *)cardsFromMounts:(NSArray *)mounts roots:(NSArray *)roots
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *deviceOf = [NSMutableDictionary dictionary];
    NSMutableArray *candidates = [NSMutableArray array];
    for (PLMount *m in mounts) {
        NSString *point = [m.mountPoint stringByStandardizingPath];
        // The system's own disk is never a card, whatever it holds
        if ([point length] == 0 || [point isEqual:@"/"]) {
            continue;
        }
        if (!isCardType(m.type) && !isInsideRoots(point, roots)) {
            continue;
        }
        if (m.device) {
            deviceOf[point] = m.device;
        }
        [candidates addObject:point];
    }
    for (NSString *root in roots) {
        NSString *standard = [root stringByStandardizingPath];
        [candidates addObject:standard];
        for (NSString *name in [fm contentsOfDirectoryAtPath:standard error:NULL]) {
            if ([name hasPrefix:@"."]) {
                continue;
            }
            [candidates addObject:[standard stringByAppendingPathComponent:name]];
        }
    }
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *cards = [NSMutableArray array];
    for (NSString *point in candidates) {
        if ([seen containsObject:point]) {
            continue;
        }
        [seen addObject:point];
        NSString *dcim = dcimFolderIn(point);
        if (dcim == nil) {
            continue;
        }
        PLCameraCard *card = [[PLCameraCard alloc] initWithMountPoint:point device:deviceOf[point] dcim:dcim];
        struct stat st;
        if (stat([dcim fileSystemRepresentation], &st) == 0) {
            card.stamp = [NSString stringWithFormat:@"%llu:%llu:%lld.%09ld", (unsigned long long)st.st_dev,
                                                    (unsigned long long)st.st_ino, (long long)st.st_ctim.tv_sec,
                                                    (long)st.st_ctim.tv_nsec];
        }
        [cards addObject:card];
    }
    [cards sortUsingComparator:^NSComparisonResult(PLCameraCard *a, PLCameraCard *b) {
        // Lowercased first: the numeric search ignores the case flag
        NSComparisonResult r = [[a.name lowercaseString] compare:[b.name lowercaseString] options:NSNumericSearch];
        return r != NSOrderedSame ? r : [a.mountPoint compare:b.mountPoint];
    }];
    return cards;
}

+ (NSArray *)titlesForCards:(NSArray *)cards
{
    NSCountedSet *names = [[NSCountedSet alloc] init];
    for (PLCameraCard *card in cards) {
        [names addObject:card.name ?: @""];
    }
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    for (PLCameraCard *card in cards) {
        NSString *name = card.name ?: @"";
        if ([names countForObject:name] < 2) {
            [titles addObject:name];
            continue;
        }
        NSUInteger n = [seen[name] unsignedIntegerValue] + 1;
        seen[name] = @(n);
        // The device is what the person can find again (in Disk Utility,
        // in the system's messages); a number when the system gave none
        if ([card.device hasPrefix:@"/dev/"]) {
            [titles addObject:[NSString stringWithFormat:@"%@ (%@)", name, [card.device lastPathComponent]]];
        } else if (n == 1) {
            [titles addObject:name];
        } else {
            [titles addObject:[NSString stringWithFormat:@"%@ %lu", name, (unsigned long)n]];
        }
    }
    return titles;
}

+ (NSArray *)systemMounts
{
#ifdef PL_HAS_GETMNTINFO
    struct statfs *list = NULL;
    int count = getmntinfo(&list, MNT_NOWAIT);
    NSMutableArray *mounts = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        PLMount *m = [[PLMount alloc] init];
        m.device = [NSString stringWithUTF8String:list[i].f_mntfromname];
        m.mountPoint = [NSString stringWithUTF8String:list[i].f_mntonname];
        m.type = [NSString stringWithUTF8String:list[i].f_fstypename];
        if (m.mountPoint) {
            [mounts addObject:m];
        }
    }
    return mounts;
#else
    // The proc file reports a size of 0, so it is read to its end in
    // pieces rather than by its size
    FILE *f = fopen("/proc/self/mounts", "r");
    if (f == NULL) {
        f = fopen("/etc/mtab", "r");
    }
    if (f == NULL) {
        return @[];
    }
    NSMutableData *data = [NSMutableData data];
    char buffer[4096];
    size_t n;
    while ((n = fread(buffer, 1, sizeof(buffer), f)) > 0) {
        [data appendBytes:buffer length:n];
    }
    fclose(f);
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [self mountsFromMountTable:text ?: @""];
#endif
}

+ (NSArray *)currentCards
{
    return [self cardsFromMounts:[self systemMounts] roots:[self mountRootsForUser:NSUserName()]];
}

+ (NSString *)ejectToolInSearchPath:(NSString *)searchPath
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *folder in [searchPath componentsSeparatedByString:@":"]) {
        if ([folder length] == 0) {
            continue;
        }
        NSString *tool = [folder stringByAppendingPathComponent:@"udisksctl"];
        if ([fm isExecutableFileAtPath:tool]) {
            return tool;
        }
    }
    return nil;
}

+ (NSString *)ejectFailureMessageForTool:(NSString *)tool arguments:(NSArray *)arguments status:(int)status
                                  output:(NSString *)output
{
    NSString *name = [tool lastPathComponent];
    if (status < 0) {
        return [NSString stringWithFormat:NSLocalizedString(@"%@ could not be started.", nil), name];
    }
    if ([output rangeOfString:@"busy" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        return NSLocalizedString(@"A program may still be using the card. Close it and try again.", nil);
    }
    NSString *step = [arguments count] > 0 ? [NSString stringWithFormat:@"%@ %@", name, arguments[0]] : name;
    // The first line that says something; the tool's later lines repeat it
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSString *line in [output componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *said = [line stringByTrimmingCharactersInSet:space];
        if ([said length] > 0) {
            return [NSString stringWithFormat:NSLocalizedString(@"%@ failed: %@", nil), step, said];
        }
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%@ failed with status %d.", nil), step, status];
}

+ (NSArray *)ejectArgumentsForCard:(PLCameraCard *)card
{
    // udisksctl only knows block devices; a camera mounted by a FUSE
    // program is let go by that program
    if (![card.device hasPrefix:@"/dev/"]) {
        return nil;
    }
    return @[@[@"unmount", @"-b", card.device], @[@"power-off", @"-b", card.device]];
}

@end
