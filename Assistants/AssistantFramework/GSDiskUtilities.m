/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// GSDiskUtilities.m
// GSAssistantFramework - Disk Management Utilities
//

#import "GSDiskUtilities.h"
#import "GSAssistantLocalization.h"

@implementation GSDisk

@synthesize deviceName, description, size, geomName, isRemovable, isWritable;

@end

@implementation GSDiskUtilities

#pragma mark - Platform detection

+ (BOOL)toolAvailable:(NSString *)path
{
    return [[NSFileManager defaultManager] isExecutableFileAtPath:path];
}

+ (NSString *)captureOutputOfTool:(NSString *)path arguments:(NSArray *)args
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:path];
    if (args) [task setArguments:args];

    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:pipe];

    NSFileHandle *file = [pipe fileHandleForReading];

    @try {
        [task launch];
        [task waitUntilExit];

        NSData *data = [file readDataToEndOfFile];
        return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    } @catch (NSException *exception) {
        return nil;
    }
}

+ (NSString *)valueFromPairsLine:(NSString *)line forKey:(NSString *)key
{
    NSString *pattern = [NSString stringWithFormat:@"%@=\"", key];
    NSRange range = [line rangeOfString:pattern];
    if (range.location == NSNotFound) return nil;

    NSUInteger start = range.location + range.length;
    NSInteger end = start;
    while (end < (NSInteger)[line length] && [line characterAtIndex:end] != '"') {
        end++;
    }
    if (end >= (NSInteger)start) {
        return [line substringWithRange:NSMakeRange(start, end - start)];
    }
    return nil;
}

#pragma mark - Main API (dispatches to platform)

+ (NSArray *)getAvailableDisks
{
    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: getAvailableDisks");

    if ([self toolAvailable:@"/bin/lsblk"]) {
        return [self getAvailableDisksLinux];
    }
    if ([self toolAvailable:@"/sbin/geom"]) {
        return [self getAvailableDisksFreeBSD];
    }
    if ([self toolAvailable:@"/sbin/sysctl"]) {
        return [self getAvailableDisksBSD];
    }

    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: No disk enumeration tool found");
    return @[];
}

+ (GSDisk *)getDiskInfo:(NSString *)deviceName
{
    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: getDiskInfo: %@", deviceName);

    if ([self toolAvailable:@"/bin/lsblk"]) {
        return [self getDiskInfoLinux:deviceName];
    }
    if ([self toolAvailable:@"/sbin/geom"]) {
        return [self getDiskInfoFreeBSD:deviceName];
    }
    if ([self toolAvailable:@"/sbin/sysctl"]) {
        return [self getDiskInfoBSD:deviceName];
    }

    return nil;
}

+ (BOOL)unmountPartitionsForDisk:(NSString *)deviceName
{
    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: unmountPartitionsForDisk: %@", deviceName);
    return [self unmountPartitionsForDisk:deviceName using:^BOOL(NSArray *mountPoints) {
        for (NSString *mountPoint in mountPoints) {
            NSTask *task = [[NSTask alloc] init];
            [task setLaunchPath:GSUmountToolPath];
            [task setArguments:@[mountPoint]];
            [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
            @try {
                [task launch];
                [task waitUntilExit];
            } @catch (NSException *exception) {
                return NO;
            }
        }
        return YES;
    }];
}

#pragma mark - Mounts

/* The tools' file; see gw-unmount in the workspace. */
static NSString *const GSUnmountAnnouncementFile = @"/tmp/.gw-umount-flag";

static NSString *GSUnescapeMountField(NSString *field)
{
    if ([field rangeOfString:@"\\"].location == NSNotFound) {
        return field;
    }
    NSData *bytes = [field dataUsingEncoding:NSUTF8StringEncoding];
    const char *in = [bytes bytes];
    NSUInteger length = [bytes length];
    NSMutableData *out = [NSMutableData dataWithCapacity:length];
    for (NSUInteger i = 0; i < length; i++) {
        if (in[i] == '\\' && i + 3 < length
            && in[i + 1] >= '0' && in[i + 1] <= '3' && in[i + 2] >= '0' && in[i + 2] <= '7'
            && in[i + 3] >= '0' && in[i + 3] <= '7') {
            char c = (char)(((in[i + 1] - '0') << 6) | ((in[i + 2] - '0') << 3) | (in[i + 3] - '0'));
            [out appendBytes:&c length:1];
            i += 3;
        } else {
            [out appendBytes:&in[i] length:1];
        }
    }
    return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: field;
}

+ (NSArray *)mountTableFromProcMounts:(NSString *)text
{
    NSMutableArray *table = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([fields count] < 2 || [fields[0] length] == 0 || [fields[1] length] == 0) {
            continue;
        }
        [table addObject:@[ GSUnescapeMountField(fields[0]), GSUnescapeMountField(fields[1]) ]];
    }
    return table;
}

/* The partitions device labels stand for ("msdosfs/EFISYS" for "da0p1"),
   from "glabel status -s"; empty where there is no glabel. */
+ (NSDictionary *)labelProviders
{
    NSMutableDictionary *providers = [NSMutableDictionary dictionary];
    if (![self toolAvailable:@"/sbin/glabel"]) {
        return providers;
    }
    NSString *output = [self captureOutputOfTool:@"/sbin/glabel" arguments:@[@"status", @"-s"]];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSMutableArray *fields = [NSMutableArray array];
        for (NSString *field in [line componentsSeparatedByCharactersInSet:
                 [NSCharacterSet whitespaceCharacterSet]]) {
            if ([field length] > 0) {
                [fields addObject:field];
            }
        }
        if ([fields count] >= 3) {
            providers[fields[0]] = [fields lastObject];
        }
    }
    return providers;
}

+ (NSArray *)mountTable
{
    NSString *proc = [NSString stringWithContentsOfFile:@"/proc/self/mounts"
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    if ([proc length] > 0) {
        return [self mountTableFromProcMounts:proc];
    }
    /* The BSDs: mount(8) prints "device on mountpoint (type, options)". */
    NSString *output = [self captureOutputOfTool:@"/sbin/mount" arguments:@[]];
    NSDictionary *providers = [self labelProviders];
    NSMutableArray *table = [NSMutableArray array];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSRange on = [line rangeOfString:@" on "];
        NSRange type = [line rangeOfString:@" (" options:NSBackwardsSearch];
        if (on.location == NSNotFound || type.location == NSNotFound
            || type.location <= NSMaxRange(on)) {
            continue;
        }
        NSString *device = [line substringToIndex:on.location];
        NSString *label = [device hasPrefix:@"/dev/"] ? [device substringFromIndex:5] : nil;
        if (label != nil && providers[label] != nil) {
            device = [@"/dev/" stringByAppendingString:providers[label]];
        }
        NSRange point = NSMakeRange(NSMaxRange(on), type.location - NSMaxRange(on));
        [table addObject:@[ device, [line substringWithRange:point] ]];
    }
    return table;
}

static BOOL GSAllDigits(NSString *text, NSUInteger from, NSUInteger to)
{
    if (from >= to) {
        return NO;
    }
    for (NSUInteger i = from; i < to; i++) {
        unichar c = [text characterAtIndex:i];
        if (c < '0' || c > '9') {
            return NO;
        }
    }
    return YES;
}

+ (BOOL)isDevice:(NSString *)device onDisk:(NSString *)diskName
{
    if ([diskName length] == 0 || ![device isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSString *name = [device hasPrefix:@"/dev/"] ? [device substringFromIndex:5] : device;
    if ([name isEqualToString:diskName]) {
        return YES;
    }
    if (![name hasPrefix:diskName]) {
        return NO;
    }
    NSString *rest = [name substringFromIndex:[diskName length]];
    NSUInteger length = [rest length];
    unichar last = [diskName characterAtIndex:[diskName length] - 1];
    if (last < '0' || last > '9') {
        /* sda: sda1, sda12 */
        return GSAllDigits(rest, 0, length);
    }
    unichar first = [rest characterAtIndex:0];
    if (length == 1) {
        /* sd0: the OpenBSD partitions sd0a to sd0p */
        return first >= 'a' && first <= 'p';
    }
    if (first == 'p') {
        /* nvme0n1p1, mmcblk0p2, da0p1 */
        return GSAllDigits(rest, 1, length);
    }
    if (first == 's') {
        /* da0s1, da0s1a */
        unichar end = [rest characterAtIndex:length - 1];
        if (end >= 'a' && end <= 'z' && length > 2) {
            return GSAllDigits(rest, 1, length - 1);
        }
        return GSAllDigits(rest, 1, length);
    }
    return NO;
}

+ (NSArray *)mountPointsOfDisk:(NSString *)diskName inMountTable:(NSArray *)table
{
    NSMutableArray *points = [NSMutableArray array];
    for (NSArray *entry in table) {
        if ([entry count] >= 2 && [self isDevice:entry[0] onDisk:diskName]
            && ![points containsObject:entry[1]]) {
            [points addObject:entry[1]];
        }
    }
    /* Inner mounts first, so a mount point is free when it is unmounted. */
    return [points sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        if ([a length] != [b length]) {
            return [a length] > [b length] ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a compare:b];
    }];
}

/* Distributed notifications go out from the main thread, where the
   connection to the notification server lives. */
+ (void)postUnmountNotifications:(NSArray *)arguments
{
    NSString *name = arguments[0];
    NSDistributedNotificationCenter *center = [NSDistributedNotificationCenter defaultCenter];
    for (NSString *mountPoint in arguments[1]) {
        @try {
            [center postNotificationName:name
                                  object:nil
                                userInfo:@{ @"GWUnmountPath": mountPoint }
                      deliverImmediately:YES];
        } @catch (NSException *exception) {
            NSDebugLLog(@"gwcomp", @"GSDiskUtilities: could not post %@: %@", name, [exception reason]);
        }
    }
}

+ (void)postUnmountNotification:(NSString *)name mountPoints:(NSArray *)mountPoints
{
    if ([mountPoints count] == 0) {
        return;
    }
    [self performSelectorOnMainThread:@selector(postUnmountNotifications:)
                           withObject:@[ name, mountPoints ]
                        waitUntilDone:YES];
}

+ (void)announceUnmountOfMountPoints:(NSArray *)mountPoints file:(NSString *)file
{
    if ([mountPoints count] == 0) {
        return;
    }
    NSString *text = [[mountPoints componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    [text writeToFile:file ?: GSUnmountAnnouncementFile atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [self postUnmountNotification:@"GWWorkspaceWillUnmountNotification" mountPoints:mountPoints];
}

+ (void)reportUnmountOfMountPoints:(NSArray *)mountPoints
{
    [self postUnmountNotification:@"GWWorkspaceDidUnmountNotification" mountPoints:mountPoints];
}

+ (BOOL)unmountPartitionsForDisk:(NSString *)diskName using:(BOOL (^)(NSArray *mountPoints))unmount
{
    NSArray *mounted = [self mountPointsOfDisk:diskName inMountTable:[self mountTable]];
    if ([mounted count] == 0) {
        return YES;
    }
    [self announceUnmountOfMountPoints:mounted file:nil];
    unmount(mounted);
    NSArray *remaining = [self mountPointsOfDisk:diskName inMountTable:[self mountTable]];
    NSMutableArray *gone = [mounted mutableCopy];
    [gone removeObjectsInArray:remaining];
    [self reportUnmountOfMountPoints:gone];
    return [remaining count] == 0;
}

+ (BOOL)unmountPartitionsAfterWritingDisk:(NSString *)diskName
                              quietPeriod:(NSTimeInterval)quietPeriod
                                    limit:(NSTimeInterval)limit
                                    using:(BOOL (^)(NSArray *mountPoints))unmount
{
    NSDate *start = [NSDate date];
    NSDate *lastMount = start;
    BOOL clean = YES;
    while (YES) {
        NSArray *mounted = [self mountPointsOfDisk:diskName inMountTable:[self mountTable]];
        if ([mounted count] > 0) {
            clean = [self unmountPartitionsForDisk:diskName using:unmount];
            lastMount = [NSDate date];
        }
        NSTimeInterval elapsed = -[start timeIntervalSinceNow];
        if (-[lastMount timeIntervalSinceNow] >= quietPeriod || elapsed >= limit) {
            break;
        }
        [NSThread sleepForTimeInterval:0.25];
    }
    return clean && [[self mountPointsOfDisk:diskName inMountTable:[self mountTable]] count] == 0;
}

#pragma mark - Linux (lsblk)

+ (NSArray *)getAvailableDisksLinux
{
    NSMutableArray *disks = [NSMutableArray array];

    NSString *output = [self captureOutputOfTool:@"/bin/lsblk"
        arguments:@[@"-d", @"-n", @"-P", @"-b",
            @"-o", @"NAME,SIZE,RM,RO,MODEL,TRAN,VENDOR"]];

    if (!output) return disks;

    NSArray *lines = [output componentsSeparatedByString:@"\n"];

    for (NSString *line in lines) {
        if ([line length] == 0) continue;

        NSString *name = [self valueFromPairsLine:line forKey:@"NAME"];
        if (!name) continue;

        // Skip pseudo-devices
        if ([name hasPrefix:@"loop"] || [name hasPrefix:@"ram"] ||
            [name hasPrefix:@"zram"] || [name hasPrefix:@"dm-"]) {
            continue;
        }

        GSDisk *disk = [[GSDisk alloc] init];
        disk.deviceName = name;
        disk.geomName = name;
        disk.size = [[self valueFromPairsLine:line forKey:@"SIZE"] longLongValue];
        disk.isRemovable = [[self valueFromPairsLine:line forKey:@"RM"] isEqualToString:@"1"];

        NSString *ro = [self valueFromPairsLine:line forKey:@"RO"];
        disk.isWritable = ![ro isEqualToString:@"1"];

        NSString *model = [self valueFromPairsLine:line forKey:@"MODEL"];
        NSString *vendor = [self valueFromPairsLine:line forKey:@"VENDOR"];
        NSString *tran = [self valueFromPairsLine:line forKey:@"TRAN"];

        if ([model length] > 0) {
            disk.description = model;
        } else if ([vendor length] > 0) {
            disk.description = vendor;
        } else {
            disk.description = [NSString stringWithFormat:@"/dev/%@", name];
        }

        // Mark USB transport devices as removable even if RM flag not set
        if ([tran isEqualToString:@"usb"] ||
            [tran isEqualToString:@"ieee1394"] ||
            [tran isEqualToString:@"ssd"] == NO) {
            // Keep existing RM value
        }
        if ([tran isEqualToString:@"usb"]) {
            disk.isRemovable = YES;
        }

        if (disk.size > 0) {
            [disks addObject:disk];
        }
    }

    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: Found %lu disks (Linux)",
        (unsigned long)[disks count]);
    return disks;
}

+ (GSDisk *)getDiskInfoLinux:(NSString *)deviceName
{
    NSString *output = [self captureOutputOfTool:@"/bin/lsblk"
        arguments:@[@"-d", @"-n", @"-P", @"-b",
            @"-o", @"NAME,SIZE,RM,RO,MODEL,TRAN,VENDOR",
            [@"/dev/" stringByAppendingString:deviceName]]];

    if (!output) return nil;

    GSDisk *disk = [[GSDisk alloc] init];
    disk.deviceName = deviceName;
    disk.geomName = deviceName;
    disk.size = [[self valueFromPairsLine:output forKey:@"SIZE"] longLongValue];
    disk.isRemovable = [[self valueFromPairsLine:output forKey:@"RM"] isEqualToString:@"1"];
    disk.isWritable = ![[self valueFromPairsLine:output forKey:@"RO"] isEqualToString:@"1"];

    NSString *model = [self valueFromPairsLine:output forKey:@"MODEL"];
    NSString *vendor = [self valueFromPairsLine:output forKey:@"VENDOR"];
    NSString *tran = [self valueFromPairsLine:output forKey:@"TRAN"];

    if ([model length] > 0) {
        disk.description = model;
    } else if ([vendor length] > 0) {
        disk.description = vendor;
    } else {
        disk.description = GSAFLocalizedString(@"Unknown Device", @"Disk without a description");
    }

    if ([tran isEqualToString:@"usb"]) {
        disk.isRemovable = YES;
    }

    if ([deviceName hasPrefix:@"cd"] || [deviceName hasPrefix:@"sr"]) {
        return nil;
    }

    return disk;
}

#pragma mark - FreeBSD (geom)

+ (NSArray *)getAvailableDisksFreeBSD
{
    NSMutableArray *disks = [NSMutableArray array];

    NSString *output = [self captureOutputOfTool:@"/sbin/geom"
        arguments:@[@"disk", @"status", @"-s"]];

    if (!output) return disks;

    NSArray *lines = [output componentsSeparatedByString:@"\n"];

    for (NSString *line in lines) {
        NSString *trimmedLine = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([trimmedLine length] == 0) continue;

        NSArray *components = [trimmedLine componentsSeparatedByCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        NSMutableArray *filtered = [NSMutableArray array];

        for (NSString *component in components) {
            if ([component length] > 0) {
                [filtered addObject:component];
            }
        }

        if ([filtered count] >= 3) {
            NSString *name = [filtered objectAtIndex:0];
            GSDisk *disk = [self getDiskInfoFreeBSD:name];
            if (disk && disk.size > 0) {
                [disks addObject:disk];
            }
        }
    }

    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: Found %lu disks (FreeBSD)",
        (unsigned long)[disks count]);
    return disks;
}

+ (GSDisk *)getDiskInfoFreeBSD:(NSString *)deviceName
{
    NSString *output = [self captureOutputOfTool:@"/sbin/geom"
        arguments:@[@"disk", @"list", deviceName]];

    if (!output) return nil;

    GSDisk *disk = [[GSDisk alloc] init];
    disk.deviceName = deviceName;
    disk.geomName = deviceName;
    disk.description = GSAFLocalizedString(@"Unknown Device", @"Disk without a description");
    disk.size = 0;
    disk.isRemovable = [deviceName hasPrefix:@"da"];
    disk.isWritable = YES;

    NSArray *lines = [output componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
        NSString *trimmedLine = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];

        if ([trimmedLine containsString:@"descr:"]) {
            NSRange range = [trimmedLine rangeOfString:@"descr:"];
            if (range.location != NSNotFound) {
                NSString *desc = [trimmedLine substringFromIndex:range.location + range.length];
                desc = [desc stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
                if ([desc length] > 0) {
                    disk.description = desc;
                }
            }
        } else if ([trimmedLine containsString:@"Mediasize:"]) {
            NSRange range = [trimmedLine rangeOfString:@"Mediasize:"];
            if (range.location != NSNotFound) {
                NSString *sizeStr = [trimmedLine substringFromIndex:range.location + range.length];
                sizeStr = [sizeStr stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
                NSRange parenRange = [sizeStr rangeOfString:@" "];
                if (parenRange.location != NSNotFound) {
                    sizeStr = [sizeStr substringToIndex:parenRange.location];
                }
                disk.size = [sizeStr longLongValue];
            }
        }
    }

    if ([deviceName hasPrefix:@"cd"]) {
        return nil;
    }

    return disk;
}

#pragma mark - OpenBSD / NetBSD (sysctl)

+ (NSArray *)getAvailableDisksBSD
{
    NSMutableArray *disks = [NSMutableArray array];

    NSString *output = [self captureOutputOfTool:@"/sbin/sysctl"
        arguments:@[@"hw.disknames"]];

    if (!output) return disks;

    // Format: hw.disknames=wd0:xxxx,cd0:xxxx,sd0:xxxx
    NSRange eqRange = [output rangeOfString:@"="];
    if (eqRange.location == NSNotFound) return disks;

    NSString *list = [output substringFromIndex:eqRange.location + 1];
    list = [list stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSArray *entries = [list componentsSeparatedByString:@","];

    for (NSString *entry in entries) {
        if ([entry length] == 0) continue;

        // Each entry: wd0:xxxx  (name:identifier)
        NSRange colonRange = [entry rangeOfString:@":"];
        NSString *name;
        if (colonRange.location != NSNotFound) {
            name = [entry substringToIndex:colonRange.location];
        } else {
            name = entry;
        }

        // Skip CD-ROM drives
        if ([name hasPrefix:@"cd"]) continue;

        GSDisk *disk = [self getDiskInfoBSD:name];
        if (disk && disk.size > 0) {
            [disks addObject:disk];
        }
    }

    // On OpenBSD/NetBSD, also try dmesg for USB device descriptions
    // Fallback: use disklabel to get sizes
    for (GSDisk *disk in disks) {
        if (disk.size == 0) {
            // Try to get size from dk or disklabel
        }
    }

    NSDebugLLog(@"gwcomp", @"GSDiskUtilities: Found %lu disks (BSD via sysctl)",
        (unsigned long)[disks count]);
    return disks;
}

+ (GSDisk *)getDiskInfoBSD:(NSString *)deviceName
{
    GSDisk *disk = [[GSDisk alloc] init];
    disk.deviceName = deviceName;
    disk.geomName = deviceName;
    disk.description = GSAFLocalizedString(@"Unknown Device", @"Disk without a description");
    disk.size = 0;
    disk.isRemovable = [deviceName hasPrefix:@"sd"]; // USB/SATA drives
    disk.isWritable = YES;

    // Try disklabel for size
    NSString *dlOutput = [self captureOutputOfTool:@"/sbin/disklabel"
        arguments:@[deviceName]];

    if (dlOutput) {
        NSArray *lines = [dlOutput componentsSeparatedByString:@"\n"];
        for (NSString *line in lines) {
            NSString *trimmed = [line stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];

            // Match: "size: 12345678"
            if ([trimmed hasPrefix:@"size:"]) {
                NSString *sizeStr = [trimmed substringFromIndex:5];
                sizeStr = [sizeStr stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
                disk.size = [sizeStr longLongValue];
            }
        }
    }

    // If disklabel gave no size, try dkctl (NetBSD) or read via dmesg
    if (disk.size == 0 && [self toolAvailable:@"/usr/sbin/dkctl"]) {
        [self captureOutputOfTool:@"/usr/sbin/dkctl"
            arguments:@[deviceName, @"listdev"]];
    }

    return disk;
}

#pragma mark - Formatting

+ (NSString *)formatSize:(long long)sizeInBytes
{
    return [self formatSizeWithUnit:sizeInBytes unit:@"auto"];
}

+ (NSString *)formatSizeWithUnit:(long long)sizeInBytes unit:(NSString *)preferredUnit
{
    if ([preferredUnit isEqualToString:@"auto"]) {
        if (sizeInBytes >= 1024LL * 1024LL * 1024LL) {
            double gib = (double)sizeInBytes / (1024.0 * 1024.0 * 1024.0);
            return [NSString stringWithFormat:@"%.1f GiB", gib];
        } else if (sizeInBytes >= 1024LL * 1024LL) {
            double mib = (double)sizeInBytes / (1024.0 * 1024.0);
            return [NSString stringWithFormat:@"%.1f MiB", mib];
        } else {
            double kib = (double)sizeInBytes / 1024.0;
            return [NSString stringWithFormat:@"%.1f KiB", kib];
        }
    } else if ([preferredUnit isEqualToString:@"MB"]) {
        double mb = (double)sizeInBytes / (1000.0 * 1000.0);
        return [NSString stringWithFormat:@"%.1f MB", mb];
    } else if ([preferredUnit isEqualToString:@"GB"]) {
        double gb = (double)sizeInBytes / (1000.0 * 1000.0 * 1000.0);
        return [NSString stringWithFormat:@"%.1f GB", gb];
    }
    return [self formatSize:sizeInBytes];
}

#pragma mark - Disk names

static NSString *GSDiskLocalized(NSString *key)
{
    return GSAFLocalizedString(key, @"Disk name");
}

+ (NSString *)humanReadableSize:(unsigned long long)bytes
{
    static const char *units[] = { "B", "KB", "MB", "GB", "TB", "PB" };
    double value = (double)bytes;
    NSUInteger unit = 0;
    while (value >= 1024.0 && unit < sizeof(units) / sizeof(units[0]) - 1) {
        value /= 1024.0;
        unit++;
    }
    if (unit == 0) {
        return [NSString stringWithFormat:@"%llu B", bytes];
    }
    return [NSString stringWithFormat:@"%.1f %s", value, units[unit]];
}

+ (NSString *)productNameForDiskModel:(NSString *)model
                             nodeName:(NSString *)nodeName
                            removable:(BOOL)removable
{
    NSString *trimmed = [model stringByTrimmingCharactersInSet:
                            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed length] > 0) {
        return trimmed;
    }
    // Paravirtual disks of Linux, FreeBSD and Xen guests
    for (NSString *prefix in @[@"vd", @"vtbd", @"xvd", @"xbd"]) {
        if ([nodeName hasPrefix:prefix]) {
            return GSDiskLocalized(@"Virtual Disk");
        }
    }
    for (NSString *prefix in @[@"nvme", @"nvd", @"nda"]) {
        if ([nodeName hasPrefix:prefix]) {
            return GSDiskLocalized(@"NVMe Disk");
        }
    }
    for (NSString *prefix in @[@"mmcblk", @"mmcsd"]) {
        if ([nodeName hasPrefix:prefix]) {
            return GSDiskLocalized(@"SD Card");
        }
    }
    return removable ? GSDiskLocalized(@"External Disk") : GSDiskLocalized(@"Disk");
}

+ (NSString *)displayNameForDiskWithSize:(NSString *)sizeText
                             productName:(NSString *)productName
{
    if ([sizeText length] == 0) {
        return productName;
    }
    return [NSString stringWithFormat:GSDiskLocalized(@"%@ %@"), sizeText, productName];
}

#pragma mark - Convenience methods

+ (NSArray *)getRemovableDisks
{
    NSArray *allDisks = [self getAvailableDisks];
    NSMutableArray *removableDisks = [NSMutableArray array];

    for (GSDisk *disk in allDisks) {
        if (disk.isRemovable) {
            [removableDisks addObject:disk];
        }
    }

    return removableDisks;
}

+ (NSArray *)getDisksWithMinimumSize:(long long)minimumBytes
{
    NSArray *allDisks = [self getAvailableDisks];
    NSMutableArray *suitableDisks = [NSMutableArray array];

    for (GSDisk *disk in allDisks) {
        if (disk.size >= minimumBytes) {
            [suitableDisks addObject:disk];
        }
    }

    return suitableDisks;
}

@end
