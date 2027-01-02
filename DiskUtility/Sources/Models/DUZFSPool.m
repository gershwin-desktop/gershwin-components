/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUZFSPool.h"

#import "DUParsing.h"
#import "DUZFSVolume.h"

// Older than this a check no longer says much about the disks of today.
static const NSTimeInterval kCheckAgeSeconds = 35.0 * 24 * 60 * 60;

static BOOL DUZFSHealthFailed(DUZFSHealth health)
{
    return health == DUZFSHealthFaulted || health == DUZFSHealthOffline;
}

// The groups that hold no copy of the data.
static BOOL DUZFSIsAuxiliaryKind(NSString *kind)
{
    return [@[ @"logs", @"cache", @"spares", @"special", @"dedup" ]
        containsObject:kind];
}

@implementation DUZFSDisk

- (instancetype)init
{
    if ((self = [super init]) != nil) {
        _children = @[];
    }
    return self;
}

- (BOOL)isGroup
{
    return ![_kind isEqualToString:@"disk"];
}

- (NSString *)displayName
{
    NSString *kind = _kind;
    if (![self isGroup] && _diskName != nil) {
        return _diskName;
    }
    if ([kind isEqualToString:@"mirror"]) {
        return NSLocalizedString(@"Mirrored Set", nil);
    }
    if ([kind isEqualToString:@"raidz1"]) {
        return NSLocalizedString(@"Parity Set (1 disk may fail)", nil);
    }
    if ([kind isEqualToString:@"raidz2"]) {
        return NSLocalizedString(@"Parity Set (2 disks may fail)", nil);
    }
    if ([kind isEqualToString:@"raidz3"]) {
        return NSLocalizedString(@"Parity Set (3 disks may fail)", nil);
    }
    if ([kind isEqualToString:@"draid"]) {
        return NSLocalizedString(@"Parity Set", nil);
    }
    if ([kind isEqualToString:@"replacing"]) {
        return NSLocalizedString(@"Disk Being Replaced", nil);
    }
    if ([kind isEqualToString:@"spare"]) {
        return NSLocalizedString(@"Spare in Use", nil);
    }
    if ([kind isEqualToString:@"logs"]) {
        return NSLocalizedString(@"Log Disks", nil);
    }
    if ([kind isEqualToString:@"cache"]) {
        return NSLocalizedString(@"Cache Disks", nil);
    }
    if ([kind isEqualToString:@"spares"]) {
        return NSLocalizedString(@"Spare Disks", nil);
    }
    if ([kind isEqualToString:@"special"]) {
        return NSLocalizedString(@"Special Disks", nil);
    }
    if ([kind isEqualToString:@"dedup"]) {
        return NSLocalizedString(@"Duplicate Table Disks", nil);
    }
    if (_devicePath != nil) {
        return _devicePath.lastPathComponent;
    }
    if ([_note hasPrefix:@"was "]) {
        return [_note substringFromIndex:4].lastPathComponent;
    }
    return NSLocalizedString(@"Missing Disk", nil);
}

- (NSString *)localizedStatus
{
    if ([_note containsString:@"resilvering"]) {
        return NSLocalizedString(@"Rebuilding", nil);
    }
    NSDictionary<NSString *, NSString *> *words = @{
        @"ONLINE" : NSLocalizedString(@"Online", nil),
        @"DEGRADED" : NSLocalizedString(@"Degraded", nil),
        @"FAULTED" : NSLocalizedString(@"Failed", nil),
        @"OFFLINE" : NSLocalizedString(@"Turned Off", nil),
        @"UNAVAIL" : NSLocalizedString(@"Missing", nil),
        @"REMOVED" : NSLocalizedString(@"Missing", nil),
        @"AVAIL" : NSLocalizedString(@"Ready", nil),
        @"INUSE" : NSLocalizedString(@"In Use", nil),
    };
    return words[_stateWord] ?: (_stateWord ?: @"");
}

@end

@implementation DUZFSScan
@end

@implementation DUZFSPool

- (instancetype)initWithIdentifier:(NSString *)identifier
{
    if ((self = [super initWithType:DUStorageObjectTypePool
                         identifier:identifier]) != nil) {
        _disks = @[];
        _damagedFiles = @[];
    }
    return self;
}

static void DUZFSFlatten(NSArray<DUZFSDisk *> *disks,
                         NSMutableArray<DUZFSDisk *> *into)
{
    for (DUZFSDisk *disk in disks) {
        [into addObject:disk];
        DUZFSFlatten(disk.children, into);
    }
}

- (NSArray<DUZFSDisk *> *)flattenedDisks
{
    NSMutableArray<DUZFSDisk *> *all = [NSMutableArray array];
    DUZFSFlatten(_disks, all);
    return all;
}

- (NSArray<NSString *> *)devicePaths
{
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (DUZFSDisk *disk in [self flattenedDisks]) {
        // A spare in use appears twice.
        if (!disk.isGroup && disk.devicePath != nil &&
            ![paths containsObject:disk.devicePath]) {
            [paths addObject:disk.devicePath];
        }
    }
    return paths;
}

- (NSString *)localizedLayout
{
    NSMutableArray<DUZFSDisk *> *data = [NSMutableArray array];
    for (DUZFSDisk *disk in _disks) {
        if (!DUZFSIsAuxiliaryKind(disk.kind)) {
            [data addObject:disk];
        }
    }
    NSUInteger mirrors = 0;
    NSUInteger parity = 0;
    for (DUZFSDisk *disk in data) {
        if ([disk.kind isEqualToString:@"mirror"]) {
            mirrors++;
        } else if ([disk.kind hasPrefix:@"raidz"] ||
                   [disk.kind isEqualToString:@"draid"]) {
            parity++;
        }
    }
    if (data.count == 0) {
        return NSLocalizedString(@"Unknown", nil);
    }
    if (mirrors == 0 && parity == 0) {
        return data.count == 1 ? NSLocalizedString(@"Single Disk", nil)
                               : NSLocalizedString(@"Striped", nil);
    }
    if (mirrors == data.count) {
        return mirrors == 1
            ? NSLocalizedString(@"Mirrored", nil)
            : NSLocalizedString(@"Striped and Mirrored", nil);
    }
    if (parity == data.count) {
        return NSLocalizedString(@"Striped with Parity", nil);
    }
    return NSLocalizedString(@"Mixed", nil);
}

- (NSString *)localizedHealth
{
    switch (_health) {
    case DUZFSHealthOnline:
        return NSLocalizedString(@"Healthy", nil);
    case DUZFSHealthDegraded:
        return NSLocalizedString(@"Degraded", nil);
    case DUZFSHealthFaulted:
        return NSLocalizedString(@"Failed", nil);
    case DUZFSHealthOffline:
        return NSLocalizedString(@"Turned Off", nil);
    case DUZFSHealthUnknown:
        break;
    }
    return NSLocalizedString(@"Unknown", nil);
}

// Further disks of the group that may fail before files are lost.
static NSInteger DUZFSRemainingTolerance(DUZFSDisk *group)
{
    if (group == nil) {
        return -1;
    }
    NSUInteger failed = 0;
    for (DUZFSDisk *child in group.children) {
        if (DUZFSHealthFailed(child.health)) {
            failed++;
        }
    }
    NSInteger tolerated = 0;
    if ([group.kind isEqualToString:@"mirror"] ||
        [group.kind isEqualToString:@"replacing"] ||
        [group.kind isEqualToString:@"spare"]) {
        tolerated = (NSInteger)group.children.count - 1;
    } else if ([group.kind hasPrefix:@"raidz"]) {
        tolerated = [[group.kind substringFromIndex:5] integerValue];
    } else if ([group.kind isEqualToString:@"draid"]) {
        tolerated = 1;
    }
    NSInteger remaining = tolerated - (NSInteger)failed;
    // A replacement inside a mirror or parity set adds no copy of its own,
    // but the set around it still counts.
    DUZFSDisk *outer = group.parent;
    if (outer != nil && !DUZFSIsAuxiliaryKind(outer.kind)) {
        NSInteger around = DUZFSRemainingTolerance(outer);
        remaining = MAX(remaining, around);
    }
    return remaining;
}

- (NSArray<NSString *> *)adviceAtDate:(NSDate *)now
{
    if (!_imported) {
        return @[];
    }
    NSMutableArray<NSString *> *advice = [NSMutableArray array];
    if (_unreadable && _health != DUZFSHealthFaulted) {
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"The volumes of \"%@\" cannot be read now, so "
                              @"the pool cannot be changed. Restart the "
                              @"computer if this does not go away.", nil),
            _poolName]];
    }
    if (_health == DUZFSHealthFaulted) {
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"The pool \"%@\" cannot be used because too "
                              @"many of its disks are missing or have failed. "
                              @"Reconnect the disks, then choose Repair Disk "
                              @"on the First Aid tab.", nil), _poolName]];
    }

    for (DUZFSDisk *disk in [self flattenedDisks]) {
        if (disk.isGroup || !DUZFSHealthFailed(disk.health)) {
            continue;
        }
        NSString *problem = disk.health == DUZFSHealthOffline
            ? NSLocalizedString(@"is turned off", nil)
            : ([disk.stateWord isEqualToString:@"FAULTED"]
                   ? NSLocalizedString(@"has failed", nil)
                   : NSLocalizedString(@"is missing", nil));
        NSString *action = disk.health == DUZFSHealthOffline
            ? NSLocalizedString(@"Turn it on again on the RAID tab.", nil)
            : NSLocalizedString(@"Reconnect it, or replace it on the RAID "
                                @"tab.", nil);
        DUZFSDisk *group = disk.parent;
        NSString *safety;
        if (group != nil && DUZFSIsAuxiliaryKind(group.kind)) {
            safety = NSLocalizedString(@"Your data is still safe.", nil);
        } else {
            NSInteger remaining = DUZFSRemainingTolerance(group);
            if (_health == DUZFSHealthFaulted || group == nil) {
                safety = NSLocalizedString(@"Files that were on it cannot be "
                                           @"read without it.", nil);
            } else if (remaining > 0) {
                safety = NSLocalizedString(@"Your data is still safe.", nil);
            } else {
                safety = NSLocalizedString(@"Your data can still be read, but "
                                           @"one more failure would lose data.",
                                           nil);
            }
        }
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"The disk \"%@\" %@. %@ %@", nil),
            disk.displayName, problem, safety, action]];
    }

    if (_scan.running && _scan.rebuilding) {
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"A disk is being rebuilt (%d%% done). Keep all "
                              @"disks connected.", nil),
            (int)(_scan.fraction * 100)]];
    }

    if (_damagedFiles.count > 0) {
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"%lu files are damaged. Restore them from a "
                              @"backup, then choose Verify Disk on the First "
                              @"Aid tab.", nil),
            (unsigned long)_damagedFiles.count]];
    }

    for (DUZFSDisk *disk in [self flattenedDisks]) {
        if (disk.isGroup || DUZFSHealthFailed(disk.health) ||
            disk.readErrors + disk.writeErrors + disk.checksumErrors == 0) {
            continue;
        }
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"The disk \"%@\" still works but has had read or "
                              @"write errors. Check its cable, then choose "
                              @"Repair Disk on the First Aid tab. Replace the "
                              @"disk if errors come back.", nil),
            disk.displayName]];
    }

    if (!(_scan.running && !_scan.rebuilding)) {
        if (_scan == nil || (!_scan.running && _scan.finishedDate == nil)) {
            [advice addObject:NSLocalizedString(
                @"This pool has never been checked. Choose Verify Disk on the "
                @"First Aid tab.", nil)];
        } else if (_scan.canceled) {
            [advice addObject:NSLocalizedString(
                @"The last check was stopped before it finished. Choose Verify "
                @"Disk on the First Aid tab.", nil)];
        } else if (_scan.rebuilding && !_scan.running) {
            [advice addObject:NSLocalizedString(
                @"This pool has not been checked since a disk was rebuilt. "
                @"Choose Verify Disk on the First Aid tab.", nil)];
        } else if (_scan.finishedDate != nil &&
                   [now timeIntervalSinceDate:_scan.finishedDate]
                       > kCheckAgeSeconds) {
            [advice addObject:NSLocalizedString(
                @"This pool has not been checked for over a month. Choose "
                @"Verify Disk on the First Aid tab.", nil)];
        }
    }

    if (_capacityBytes > 0 &&
        (double)_availableBytes < 0.1 * (double)_capacityBytes) {
        [advice addObject:[NSString stringWithFormat:
            NSLocalizedString(@"Only %@ is free. A nearly full pool gets slow; "
                              @"delete files or snapshots, or add disks on the "
                              @"RAID tab.", nil),
            [DUParsing humanReadableSizeFromBytes:_availableBytes]]];
    }
    return advice;
}

+ (DUZFSPool *)poolBehindObject:(DUStorageObject *)object
{
    return object.pool ?: [self poolOfObject:object];
}

+ (DUZFSPool *)poolOfObject:(DUStorageObject *)object
{
    for (DUStorageObject *cursor = object; cursor != nil;
         cursor = cursor.parent) {
        if ([cursor isKindOfClass:[DUZFSPool class]]) {
            return (DUZFSPool *)cursor;
        }
    }
    return nil;
}

@end
