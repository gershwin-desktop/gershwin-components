/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUZFSParser.h"

#import <time.h>

static DUZFSHealth DUZFSHealthFromWord(NSString *word)
{
    if ([word isEqualToString:@"ONLINE"] || [word isEqualToString:@"AVAIL"] ||
        [word isEqualToString:@"INUSE"]) {
        return DUZFSHealthOnline;
    }
    if ([word isEqualToString:@"DEGRADED"]) {
        return DUZFSHealthDegraded;
    }
    if ([word isEqualToString:@"OFFLINE"]) {
        return DUZFSHealthOffline;
    }
    if ([@[ @"FAULTED", @"UNAVAIL", @"SUSPENDED", @"REMOVED" ]
            containsObject:word]) {
        return DUZFSHealthFaulted;
    }
    return DUZFSHealthUnknown;
}

static NSArray<NSString *> *DUZFSWords(NSString *line)
{
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *word in [line componentsSeparatedByCharactersInSet:
                                     [NSCharacterSet whitespaceCharacterSet]]) {
        if (word.length > 0) {
            [words addObject:word];
        }
    }
    return words;
}

static NSString *DUZFSTrim(NSString *text)
{
    return [text stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// "Sat Jan  2 10:37:14 2027" as ctime(3) writes it in the C locale, in the
// local time zone. Read by hand: the locale of the process must not matter.
static NSDate *DUZFSDateFromText(NSString *text)
{
    NSArray<NSString *> *words = DUZFSWords(text);
    if (words.count != 5) {
        return nil;
    }
    NSUInteger month = [@[ @"Jan", @"Feb", @"Mar", @"Apr", @"May", @"Jun",
                           @"Jul", @"Aug", @"Sep", @"Oct", @"Nov", @"Dec" ]
        indexOfObject:words[1]];
    NSArray<NSString *> *clock = [words[3] componentsSeparatedByString:@":"];
    if (month == NSNotFound || clock.count != 3) {
        return nil;
    }
    struct tm parts = { 0 };
    parts.tm_year = (int)words[4].integerValue - 1900;
    parts.tm_mon = (int)month;
    parts.tm_mday = (int)words[2].integerValue;
    parts.tm_hour = (int)clock[0].integerValue;
    parts.tm_min = (int)clock[1].integerValue;
    parts.tm_sec = (int)clock[2].integerValue;
    parts.tm_isdst = -1;
    time_t seconds = mktime(&parts);
    return seconds == (time_t)-1
        ? nil : [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)seconds];
}

static NSString *DUZFSKind(NSString *name)
{
    for (NSString *prefix in @[ @"mirror-", @"raidz1-", @"raidz2-",
                                @"raidz3-", @"replacing-", @"spare-" ]) {
        if ([name hasPrefix:prefix]) {
            return [name substringToIndex:[name rangeOfString:@"-"].location];
        }
    }
    if ([name hasPrefix:@"draid"] && [name rangeOfString:@":"].location
        != NSNotFound) {
        return @"draid";
    }
    return @"disk";
}

static BOOL DUZFSIsAuxiliaryHeader(NSString *name)
{
    return [@[ @"logs", @"cache", @"spares", @"special", @"dedup" ]
        containsObject:name];
}

// The rows below "config:" of zpool status and zpool import. Indentation (two
// spaces per level after the tab) gives the tree; the pool's own row is at
// level 0, as are the headers of the auxiliary groups.
static NSArray<DUZFSDisk *> *DUZFSDiskTree(NSArray<NSString *> *rows,
                                           NSString *poolName, BOOL imported)
{
    NSMutableArray<DUZFSDisk *> *top = [NSMutableArray array];
    NSMutableArray<DUZFSDisk *> *stack = [NSMutableArray array];
    NSMutableArray<NSNumber *> *levels = [NSMutableArray array];

    for (NSString *row in rows) {
        NSString *body = [row hasPrefix:@"\t"] ? [row substringFromIndex:1]
                                               : row;
        NSUInteger spaces = 0;
        while (spaces < body.length && [body characterAtIndex:spaces] == ' ') {
            spaces++;
        }
        NSArray<NSString *> *words = DUZFSWords(DUZFSTrim(body));
        if (words.count == 0 || [words[0] isEqualToString:@"NAME"]) {
            continue;
        }
        NSUInteger level = spaces / 2;
        NSString *name = words[0];
        if (level == 0 && [name isEqualToString:poolName]) {
            continue;
        }
        DUZFSDisk *disk = [[DUZFSDisk alloc] init];
        disk.token = name;
        if (level == 0) {
            if (!DUZFSIsAuxiliaryHeader(name)) {
                continue;
            }
            disk.kind = name;
            disk.health = DUZFSHealthOnline;
            [stack setArray:@[ disk ]];
            [levels setArray:@[ @0 ]];
            [top addObject:disk];
            continue;
        }
        disk.kind = DUZFSKind(name);
        if (words.count > 1) {
            disk.stateWord = words[1];
            disk.health = DUZFSHealthFromWord(words[1]);
        }
        NSUInteger noteStart = 2;
        if (words.count >= 5 && [words[2] rangeOfCharacterFromSet:
                [[NSCharacterSet characterSetWithCharactersInString:
                                     @"0123456789.KMGT"] invertedSet]]
                .location == NSNotFound) {
            disk.readErrors = strtoull(words[2].UTF8String, NULL, 10);
            disk.writeErrors = strtoull(words[3].UTF8String, NULL, 10);
            disk.checksumErrors = strtoull(words[4].UTF8String, NULL, 10);
            noteStart = 5;
        }
        if (words.count > noteStart) {
            disk.note = [[words subarrayWithRange:
                NSMakeRange(noteStart, words.count - noteStart)]
                componentsJoinedByString:@" "];
        }
        if (![disk isGroup]) {
            if ([name hasPrefix:@"/"]) {
                disk.devicePath = name;
            } else if (!imported &&
                       [name rangeOfCharacterFromSet:
                                 [[NSCharacterSet decimalDigitCharacterSet]
                                     invertedSet]].location != NSNotFound) {
                // zpool import prints node names without /dev.
                disk.devicePath = [@"/dev/" stringByAppendingString:name];
            }
        }
        while (levels.count > 0 &&
               levels.lastObject.unsignedIntegerValue >= level) {
            [stack removeLastObject];
            [levels removeLastObject];
        }
        if (stack.count == 0) {
            [top addObject:disk];
        } else {
            DUZFSDisk *parent = stack.lastObject;
            disk.parent = parent;
            parent.children = [parent.children arrayByAddingObject:disk];
        }
        [stack addObject:disk];
        [levels addObject:@(level)];
    }
    return top;
}

// The text of one zpool status or zpool import report, split at "pool:".
static NSArray<NSArray<NSString *> *> *DUZFSPoolBlocks(NSString *output)
{
    NSMutableArray<NSMutableArray<NSString *> *> *blocks =
        [NSMutableArray array];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if ([DUZFSTrim(line) hasPrefix:@"pool: "]) {
            [blocks addObject:[NSMutableArray array]];
        }
        [blocks.lastObject addObject:line];
    }
    return blocks;
}

// Splits a block into "key: first line" plus its continuation lines.
static NSDictionary<NSString *, NSArray<NSString *> *> *
DUZFSSections(NSArray<NSString *> *block)
{
    static NSString *const keys[] = { @"pool", @"id", @"state", @"status",
        @"action", @"see", @"scan", @"remove", @"checkpoint", @"config",
        @"errors", @"comment" };
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *sections =
        [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *current = nil;
    for (NSString *line in block) {
        NSString *trimmed = DUZFSTrim(line);
        BOOL header = NO;
        // Rows of the configuration start with a tab and may look like
        // anything, so only lines without one can start a section.
        if (![line hasPrefix:@"\t"]) {
            for (NSUInteger i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
                NSString *prefix = [keys[i] stringByAppendingString:@":"];
                if ([trimmed hasPrefix:prefix]) {
                    current = [NSMutableArray arrayWithObject:DUZFSTrim(
                        [trimmed substringFromIndex:prefix.length])];
                    sections[keys[i]] = current;
                    header = YES;
                    break;
                }
            }
        }
        if (!header && current != nil) {
            [current addObject:line];
        }
    }
    return sections;
}

static NSString *DUZFSParagraph(NSArray<NSString *> *lines)
{
    if (lines == nil) {
        return nil;
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *line in lines) {
        if (DUZFSTrim(line).length > 0) {
            [parts addObject:DUZFSTrim(line)];
        }
    }
    return parts.count > 0 ? [parts componentsJoinedByString:@" "] : nil;
}

// The word after `before` in text, nil when absent.
static NSString *DUZFSWordAfter(NSString *text, NSString *before)
{
    NSRange range = [text rangeOfString:before];
    if (range.location == NSNotFound) {
        return nil;
    }
    return DUZFSWords([text substringFromIndex:NSMaxRange(range)]).firstObject;
}

static DUZFSScan *DUZFSScanFromLines(NSArray<NSString *> *lines)
{
    if (lines.count == 0) {
        return nil;
    }
    NSString *first = DUZFSTrim(lines[0]);
    DUZFSScan *scan = [[DUZFSScan alloc] init];
    scan.rebuilding = [first hasPrefix:@"resilver"];
    if ([first rangeOfString:@" in progress since "].location != NSNotFound ||
        [first rangeOfString:@" paused since "].location != NSNotFound) {
        scan.running = YES;
        scan.paused =
            [first rangeOfString:@" paused since "].location != NSNotFound;
        for (NSString *line in lines) {
            NSRange done = [line rangeOfString:@"% done"];
            if (done.location == NSNotFound) {
                continue;
            }
            NSString *before = [line substringToIndex:done.location];
            scan.fraction =
                DUZFSWords(before).lastObject.doubleValue / 100.0;
            NSString *rest =
                DUZFSTrim([line substringFromIndex:NSMaxRange(done)]);
            if ([rest hasPrefix:@","]) {
                rest = DUZFSTrim([rest substringFromIndex:1]);
            }
            if ([rest hasSuffix:@" to go"]) {
                scan.timeLeft = [rest substringToIndex:rest.length - 6];
            }
            NSString *repaired = DUZFSWords(DUZFSTrim(line)).firstObject;
            scan.repaired = repaired;
        }
        return scan;
    }
    scan.canceled = [first rangeOfString:@" canceled on "].location
        != NSNotFound;
    NSRange on = [first rangeOfString:@" on " options:NSBackwardsSearch];
    if (on.location != NSNotFound) {
        scan.finished = [first substringFromIndex:NSMaxRange(on)];
        scan.finishedDate = DUZFSDateFromText(scan.finished);
    }
    scan.repaired = DUZFSWordAfter(first, @"repaired ")
        ?: DUZFSWordAfter(first, @"resilvered ");
    scan.errors = DUZFSWordAfter(first, @"with ").longLongValue;
    return scan;
}

@implementation DUZFSParser

+ (NSString *)poolListColumns
{
    return @"name,guid,health,size,allocated,free,readonly,bootfs";
}

+ (NSString *)datasetListColumns
{
    return @"name,type,used,available,referenced,mountpoint,canmount,mounted,"
           @"encryption,keystatus,encryptionroot,keyformat,keylocation,"
           @"compression,compressratio,quota,reservation,usedbysnapshots,"
           @"usedbydataset,origin,volsize,readonly";
}

+ (NSString *)snapshotListColumns
{
    return @"name,creation,used,referenced,userrefs,clones";
}

+ (NSArray<NSString *> *)rowsOf:(NSString *)output columns:(NSString *)columns
                          block:(void (^)(NSArray<NSString *> *fields))block
{
    NSUInteger count = [columns componentsSeparatedByString:@","].count;
    NSMutableArray<NSString *> *rejected = [NSMutableArray array];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *fields = [line componentsSeparatedByString:@"\t"];
        if (fields.count == count) {
            block(fields);
        } else if (line.length > 0) {
            [rejected addObject:line];
        }
    }
    return rejected;
}

+ (NSArray<DUZFSPool *> *)poolsFromList:(NSString *)output
{
    NSMutableArray<DUZFSPool *> *pools = [NSMutableArray array];
    [self rowsOf:output columns:[self poolListColumns]
           block:^(NSArray<NSString *> *f) {
        DUZFSPool *pool = [[DUZFSPool alloc]
            initWithIdentifier:[@"zfs-pool-" stringByAppendingString:f[1]]];
        pool.poolName = f[0];
        pool.displayName = f[0];
        pool.backendPath = f[0];
        pool.guid = f[1];
        pool.imported = YES;
        pool.health = DUZFSHealthFromWord(f[2]);
        pool.capacityBytes = strtoull(f[3].UTF8String, NULL, 10);
        pool.usedBytes = strtoull(f[4].UTF8String, NULL, 10);
        pool.availableBytes = strtoull(f[5].UTF8String, NULL, 10);
        pool.readOnly = [f[6] isEqualToString:@"on"];
        [pools addObject:pool];
    }];
    return pools;
}

+ (void)applyStatus:(NSString *)output toPools:(NSArray<DUZFSPool *> *)pools
{
    for (NSArray<NSString *> *block in DUZFSPoolBlocks(output)) {
        NSDictionary<NSString *, NSArray<NSString *> *> *sections =
            DUZFSSections(block);
        NSString *name = sections[@"pool"].firstObject;
        DUZFSPool *pool = nil;
        for (DUZFSPool *candidate in pools) {
            if ([candidate.poolName isEqualToString:name]) {
                pool = candidate;
            }
        }
        if (pool == nil) {
            continue;
        }
        NSString *state = sections[@"state"].firstObject;
        if (state != nil) {
            pool.health = DUZFSHealthFromWord(state);
        }
        pool.statusText = DUZFSParagraph(sections[@"status"]);
        pool.disks = DUZFSDiskTree(sections[@"config"], name, YES);
        pool.scan = DUZFSScanFromLines(sections[@"scan"]);
        NSMutableArray<NSString *> *damaged = [NSMutableArray array];
        NSArray<NSString *> *errors = sections[@"errors"];
        if ([errors.firstObject hasPrefix:@"Permanent errors"]) {
            for (NSUInteger i = 1; i < errors.count; i++) {
                if (DUZFSTrim(errors[i]).length > 0) {
                    [damaged addObject:DUZFSTrim(errors[i])];
                }
            }
        }
        pool.damagedFiles = damaged;
    }
}

+ (NSArray<DUZFSPool *> *)importablePoolsFromList:(NSString *)output
{
    NSMutableArray<DUZFSPool *> *pools = [NSMutableArray array];
    for (NSArray<NSString *> *block in DUZFSPoolBlocks(output)) {
        NSDictionary<NSString *, NSArray<NSString *> *> *sections =
            DUZFSSections(block);
        NSString *name = sections[@"pool"].firstObject;
        NSString *guid = sections[@"id"].firstObject;
        if (name.length == 0 || guid.length == 0) {
            continue;
        }
        DUZFSPool *pool = [[DUZFSPool alloc]
            initWithIdentifier:[@"zfs-pool-" stringByAppendingString:guid]];
        pool.poolName = name;
        pool.displayName = name;
        pool.backendPath = name;
        pool.guid = guid;
        pool.health = DUZFSHealthFromWord(sections[@"state"].firstObject);
        pool.statusText = DUZFSParagraph(sections[@"status"]);
        pool.disks = DUZFSDiskTree(sections[@"config"], name, NO);
        [pools addObject:pool];
    }
    return pools;
}

+ (NSArray<DUZFSVolume *> *)volumesFromList:(NSString *)output
{
    NSMutableArray<DUZFSVolume *> *volumes = [NSMutableArray array];
    [self rowsOf:output columns:[self datasetListColumns]
           block:^(NSArray<NSString *> *f) {
        NSString *(^value)(NSUInteger) = ^NSString *(NSUInteger i) {
            return [f[i] isEqualToString:@"-"] ? nil : f[i];
        };
        unsigned long long (^number)(NSUInteger) =
            ^unsigned long long(NSUInteger i) {
                return strtoull(f[i].UTF8String, NULL, 10);
            };
        DUZFSVolume *volume = [[DUZFSVolume alloc]
            initWithIdentifier:[@"zfs-vol-" stringByAppendingString:f[0]]];
        volume.datasetName = f[0];
        volume.backendPath = f[0];
        NSRange slash = [f[0] rangeOfString:@"/"];
        volume.poolName = slash.location == NSNotFound
            ? f[0] : [f[0] substringToIndex:slash.location];
        volume.displayName =
            [f[0] componentsSeparatedByString:@"/"].lastObject;
        volume.filesystemType = @"zfs";
        volume.virtualDisk = [f[1] isEqualToString:@"volume"];
        volume.usedBytes = number(2);
        volume.availableBytes = number(3);
        NSString *mountpoint = value(5);
        BOOL mounted = [f[7] isEqualToString:@"yes"];
        volume.mounted = mounted;
        volume.mountPoint = mounted ? mountpoint : nil;
        volume.encrypted = value(8) != nil && ![f[8] isEqualToString:@"off"];
        volume.locked = [f[9] isEqualToString:@"unavailable"];
        volume.encryptionRoot = value(10);
        volume.usesPassword = [f[11] isEqualToString:@"passphrase"] &&
            ![f[12] hasPrefix:@"file://"] && ![f[12] hasPrefix:@"http"];
        volume.compressed = ![f[13] isEqualToString:@"off"];
        volume.compressionRatio = MAX(1.0, f[14].doubleValue);
        volume.quotaBytes = number(15);
        volume.reserveBytes = number(16);
        volume.snapshotBytes = number(17);
        volume.ownBytes = number(18);
        volume.origin = value(19);
        volume.capacityBytes = volume.virtualDisk
            ? number(20)
            : (volume.quotaBytes > 0
                   ? volume.quotaBytes
                   : volume.usedBytes + volume.availableBytes);
        volume.readOnly = [f[21] isEqualToString:@"on"];
        volume.bootEnvironment = [mountpoint isEqualToString:@"/"] &&
            ![f[6] isEqualToString:@"off"];
        volume.systemVolume = mounted && [self isSystemPath:mountpoint];

        volume.capabilities = [DUStorageCapabilities capabilitiesWithAll:NO];
        volume.capabilities.canMount = !mounted && !volume.virtualDisk &&
            mountpoint.length > 0 && [mountpoint hasPrefix:@"/"] &&
            ![f[6] isEqualToString:@"off"];
        [volumes addObject:volume];
    }];
    return volumes;
}

// Folders the running system cannot lose.
+ (BOOL)isSystemPath:(NSString *)path
{
    if ([@[ @"/", @"/usr", @"/var", @"/etc", @"/bin", @"/sbin", @"/lib",
            @"/boot", @"/root", @"/home", @"/System", @"/Local", @"/tmp" ]
            containsObject:path]) {
        return YES;
    }
    for (NSString *top in @[ @"/usr/", @"/var/", @"/boot/", @"/System/" ]) {
        if ([path hasPrefix:top]) {
            return YES;
        }
    }
    return NO;
}

+ (void)attachVolumes:(NSArray<DUZFSVolume *> *)volumes
              toPools:(NSArray<DUZFSPool *> *)pools
{
    NSMutableDictionary<NSString *, DUZFSPool *> *poolsByName =
        [NSMutableDictionary dictionary];
    for (DUZFSPool *pool in pools) {
        poolsByName[pool.poolName] = pool;
    }
    NSMutableSet<NSString *> *parents = [NSMutableSet set];
    NSMutableDictionary<NSString *, DUZFSVolume *> *byName =
        [NSMutableDictionary dictionary];
    for (DUZFSVolume *volume in volumes) {
        byName[volume.datasetName] = volume;
        [parents addObject:[volume.datasetName
                               stringByDeletingLastPathComponent]];
    }

    NSMutableDictionary<NSString *, DUStorageObject *> *shown =
        [NSMutableDictionary dictionary];
    for (DUZFSVolume *volume in volumes) {
        DUZFSPool *pool = poolsByName[volume.poolName];
        if (pool == nil) {
            continue;
        }
        if ([volume.datasetName isEqualToString:pool.poolName]) {
            pool.capacityBytes = volume.usedBytes + volume.availableBytes;
            pool.usedBytes = volume.usedBytes;
            pool.availableBytes = volume.availableBytes;
        }
        if (volume.mounted && [volume.mountPoint isEqualToString:@"/"]) {
            pool.holdsRunningSystem = YES;
        }
        DUZFSVolume *root = byName[volume.encryptionRoot ?: @""];
        if (root != nil) {
            volume.usesPassword = root.usesPassword;
        }

        // canmount=off, or a mountpoint that never puts files anywhere: such a
        // dataset only groups the ones below it.
        BOOL grouping = !volume.virtualDisk && !volume.mounted &&
            !volume.capabilities.canMount &&
            ([parents containsObject:volume.datasetName] ||
             [volume.datasetName isEqualToString:pool.poolName]);
        if (grouping) {
            continue;
        }
        DUStorageObject *parent = pool;
        NSString *above = volume.datasetName;
        while ([above rangeOfString:@"/"].location != NSNotFound) {
            above = [above stringByDeletingLastPathComponent];
            if (shown[above] != nil) {
                parent = shown[above];
                break;
            }
        }
        for (DUStorageObject *sibling in parent.children) {
            if ([sibling.displayName isEqualToString:volume.displayName]) {
                volume.displayName = [volume.datasetName
                    substringFromIndex:pool.poolName.length + 1];
            }
        }
        [parent addChild:volume];
        shown[volume.datasetName] = volume;
    }
}

+ (NSArray<DUZFSSnapshot *> *)snapshotsFromList:(NSString *)output
{
    NSMutableArray<DUZFSSnapshot *> *snapshots = [NSMutableArray array];
    [self rowsOf:output columns:[self snapshotListColumns]
           block:^(NSArray<NSString *> *f) {
        NSRange at = [f[0] rangeOfString:@"@"];
        if (at.location == NSNotFound) {
            return;
        }
        DUZFSSnapshot *snapshot = [[DUZFSSnapshot alloc] init];
        snapshot.fullName = f[0];
        snapshot.name = [f[0] substringFromIndex:NSMaxRange(at)];
        snapshot.creationDate =
            [NSDate dateWithTimeIntervalSince1970:f[1].doubleValue];
        snapshot.uniqueBytes = strtoull(f[2].UTF8String, NULL, 10);
        snapshot.referencedBytes = strtoull(f[3].UTF8String, NULL, 10);
        snapshot.holdCount = (NSUInteger)f[4].integerValue;
        snapshot.clones = [f[5] isEqualToString:@"-"] || f[5].length == 0
            ? @[] : [f[5] componentsSeparatedByString:@","];
        [snapshots addObject:snapshot];
    }];
    return snapshots;
}

+ (NSDictionary<NSString *, NSString *> *)labelFromZdb:(NSString *)output
{
    NSString *name = nil;
    NSString *guid = nil;
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = DUZFSTrim(line);
        if (name == nil && [trimmed hasPrefix:@"name: '"] &&
            [trimmed hasSuffix:@"'"] && trimmed.length > 8) {
            name = [trimmed substringWithRange:
                NSMakeRange(7, trimmed.length - 8)];
        } else if (guid == nil && [trimmed hasPrefix:@"pool_guid: "]) {
            guid = [trimmed substringFromIndex:11];
        }
    }
    return name != nil && guid != nil
        ? @{ @"name" : name, @"guid" : guid } : nil;
}

@end
