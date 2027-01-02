/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUZFSAction.h"

#import "DUZFSPool.h"
#import "DUZFSVolume.h"

NSString *const kDUZFSFormat = @"zfs";
NSString *const kDUZFSEncryptedFormat = @"zfs-encrypted";
NSString *const kDUZFSPasswordKey = @"zfsPassword";

NSString *const kDUZFSLayoutStripe = @"stripe";
NSString *const kDUZFSLayoutMirror = @"mirror";
NSString *const kDUZFSLayoutParity1 = @"raidz1";
NSString *const kDUZFSLayoutParity2 = @"raidz2";
NSString *const kDUZFSLayoutParity3 = @"raidz3";

// zfs refuses longer names; 255 bytes is the limit of a whole dataset name.
static const NSUInteger kNameLimit = 200;
static const NSUInteger kPasswordMinimum = 8;
static const NSUInteger kPasswordMaximum = 512;

@interface DUZFSAction ()
@property (nonatomic, readwrite) DUZFSActionKind kind;
@property (nonatomic, strong, readwrite) DUStorageObject *target;
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSString *layout;
@property (nonatomic, copy, readwrite) NSArray<DUStorageObject *> *devices;
@property (nonatomic, strong, readwrite) DUZFSDisk *disk;
@property (nonatomic, copy, readwrite) NSArray<DUZFSSnapshot *> *snapshots;
@property (nonatomic, copy, readwrite) NSString *password;
@property (nonatomic, readwrite) unsigned long long quotaBytes;
@property (nonatomic, readwrite) unsigned long long reserveBytes;
@property (nonatomic, readwrite) BOOL compressed;
@end

@implementation DUZFSAction

+ (instancetype)actionOfKind:(DUZFSActionKind)kind
                      target:(DUStorageObject *)target
{
    DUZFSAction *action = [[self alloc] init];
    action.kind = kind;
    action.target = target;
    return action;
}

+ (instancetype)createPoolNamed:(NSString *)name layout:(NSString *)layout
                        devices:(NSArray<DUStorageObject *> *)devices
                       password:(NSString *)passwordOrNil
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionCreatePool target:nil];
    action.name = name;
    action.layout = layout;
    action.devices = devices;
    action.password = passwordOrNil;
    return action;
}

+ (instancetype)deletePool:(DUZFSPool *)pool
{
    return [self actionOfKind:DUZFSActionDeletePool target:pool];
}

+ (instancetype)addVolumeNamed:(NSString *)name to:(DUStorageObject *)parent
                         quota:(unsigned long long)quota
                       reserve:(unsigned long long)reserve
                    compressed:(BOOL)compressed
                      password:(NSString *)passwordOrNil
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionAddVolume
                                      target:parent];
    action.name = name;
    action.quotaBytes = quota;
    action.reserveBytes = reserve;
    action.compressed = compressed;
    action.password = passwordOrNil;
    return action;
}

+ (instancetype)deleteVolume:(DUZFSVolume *)volume
{
    return [self actionOfKind:DUZFSActionDeleteVolume target:volume];
}

+ (instancetype)changeVolume:(DUZFSVolume *)volume name:(NSString *)name
                       quota:(unsigned long long)quota
                     reserve:(unsigned long long)reserve
                  compressed:(BOOL)compressed
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionChangeVolume
                                      target:volume];
    action.name = name;
    action.quotaBytes = quota;
    action.reserveBytes = reserve;
    action.compressed = compressed;
    return action;
}

+ (instancetype)unlockVolume:(DUZFSVolume *)volume password:(NSString *)password
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionUnlockVolume
                                      target:volume];
    action.password = password;
    return action;
}

+ (instancetype)lockVolume:(DUZFSVolume *)volume
{
    return [self actionOfKind:DUZFSActionLockVolume target:volume];
}

+ (instancetype)changePasswordOfVolume:(DUZFSVolume *)volume
                                    to:(NSString *)password
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionChangePassword
                                      target:volume];
    action.password = password;
    return action;
}

+ (instancetype)takeSnapshotNamed:(NSString *)name of:(DUZFSVolume *)volume
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionTakeSnapshot
                                      target:volume];
    action.name = name;
    return action;
}

+ (instancetype)deleteSnapshots:(NSArray<DUZFSSnapshot *> *)snapshots
                             of:(DUZFSVolume *)volume
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionDeleteSnapshots
                                      target:volume];
    action.snapshots = snapshots;
    return action;
}

+ (instancetype)restoreVolume:(DUZFSVolume *)volume
                   toSnapshot:(DUZFSSnapshot *)snapshot
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionRestoreSnapshot
                                      target:volume];
    action.snapshots = @[ snapshot ];
    return action;
}

+ (instancetype)copySnapshot:(DUZFSSnapshot *)snapshot of:(DUZFSVolume *)volume
               toVolumeNamed:(NSString *)name
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionCopySnapshot
                                      target:volume];
    action.snapshots = @[ snapshot ];
    action.name = name;
    return action;
}

+ (instancetype)addSpaceToPool:(DUZFSPool *)pool
                       devices:(NSArray<DUStorageObject *> *)devices
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionAddSpace target:pool];
    action.devices = devices;
    return action;
}

+ (instancetype)addSpareToPool:(DUZFSPool *)pool
                        device:(DUStorageObject *)device
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionAddSpare target:pool];
    action.devices = @[ device ];
    return action;
}

+ (instancetype)mirrorDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool
                      with:(DUStorageObject *)device
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionMirrorDisk
                                      target:pool];
    action.disk = disk;
    action.devices = @[ device ];
    return action;
}

+ (instancetype)replaceDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool
                       with:(DUStorageObject *)device
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionReplaceDisk
                                      target:pool];
    action.disk = disk;
    action.devices = @[ device ];
    return action;
}

+ (instancetype)removeDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool
{
    DUZFSAction *action = [self actionOfKind:DUZFSActionRemoveDisk
                                      target:pool];
    action.disk = disk;
    return action;
}

+ (instancetype)turnDisk:(DUZFSDisk *)disk ofPool:(DUZFSPool *)pool on:(BOOL)on
{
    DUZFSAction *action =
        [self actionOfKind:on ? DUZFSActionTurnDiskOn : DUZFSActionTurnDiskOff
                    target:pool];
    action.disk = disk;
    return action;
}

- (NSString *)title
{
    NSString *target = _target.displayName;
    NSString *format = nil;
    switch (_kind) {
    case DUZFSActionCreatePool:
        return [NSString stringWithFormat:
            NSLocalizedString(@"Create Pool %@", nil), _name];
    case DUZFSActionDeletePool:
        format = NSLocalizedString(@"Delete Pool %@", nil);
        break;
    case DUZFSActionAddVolume:
        return [NSString stringWithFormat:
            NSLocalizedString(@"Add Volume %@", nil), _name];
    case DUZFSActionDeleteVolume:
        format = NSLocalizedString(@"Delete Volume %@", nil);
        break;
    case DUZFSActionChangeVolume:
        format = NSLocalizedString(@"Change %@", nil);
        break;
    case DUZFSActionUnlockVolume:
        format = NSLocalizedString(@"Unlock %@", nil);
        break;
    case DUZFSActionLockVolume:
        format = NSLocalizedString(@"Lock %@", nil);
        break;
    case DUZFSActionChangePassword:
        format = NSLocalizedString(@"Change Password of %@", nil);
        break;
    case DUZFSActionTakeSnapshot:
        format = NSLocalizedString(@"Take Snapshot of %@", nil);
        break;
    case DUZFSActionDeleteSnapshots:
        format = NSLocalizedString(@"Delete Snapshots of %@", nil);
        break;
    case DUZFSActionRestoreSnapshot:
        format = NSLocalizedString(@"Restore %@ to Snapshot", nil);
        break;
    case DUZFSActionCopySnapshot:
        return [NSString stringWithFormat:
            NSLocalizedString(@"New Volume %@ from Snapshot", nil), _name];
    case DUZFSActionAddSpace:
        format = NSLocalizedString(@"Add Disks to %@", nil);
        break;
    case DUZFSActionMirrorDisk:
        format = NSLocalizedString(@"Mirror a Disk of %@", nil);
        break;
    case DUZFSActionReplaceDisk:
        format = NSLocalizedString(@"Replace a Disk of %@", nil);
        break;
    case DUZFSActionRemoveDisk:
        format = NSLocalizedString(@"Remove a Disk from %@", nil);
        break;
    case DUZFSActionTurnDiskOff:
        format = NSLocalizedString(@"Turn Off a Disk of %@", nil);
        break;
    case DUZFSActionTurnDiskOn:
        format = NSLocalizedString(@"Turn On a Disk of %@", nil);
        break;
    case DUZFSActionAddSpare:
        format = NSLocalizedString(@"Add a Spare Disk to %@", nil);
        break;
    }
    return [NSString stringWithFormat:format, target];
}

+ (NSString *)problemWithName:(NSString *)name forPool:(BOOL)forPool
{
    if (name.length == 0) {
        return NSLocalizedString(@"Enter a name.", nil);
    }
    if ([name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > kNameLimit) {
        return NSLocalizedString(@"The name is too long.", nil);
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        @"-_.: "];
    if ([name rangeOfCharacterFromSet:allowed.invertedSet].location
        != NSNotFound) {
        return NSLocalizedString(@"The name may only contain letters, digits, "
                                 @"spaces and - _ . :", nil);
    }
    if ([name hasPrefix:@" "] || [name hasSuffix:@" "]) {
        return NSLocalizedString(@"The name must not begin or end with a "
                                 @"space.", nil);
    }
    if ([name isEqualToString:@"."] || [name isEqualToString:@".."]) {
        return NSLocalizedString(@"This name cannot be used.", nil);
    }
    if (!forPool) {
        return nil;
    }
    NSCharacterSet *letters = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    if (![letters characterIsMember:[name characterAtIndex:0]]) {
        return NSLocalizedString(@"The name of a pool must begin with a "
                                 @"letter.", nil);
    }
    BOOL reserved = [name isEqualToString:@"log"] ||
        (name.length >= 2 && [name characterAtIndex:0] == 'c' &&
         [name characterAtIndex:1] >= '0' && [name characterAtIndex:1] <= '9');
    for (NSString *prefix in @[ @"mirror", @"raidz", @"draid", @"spare" ]) {
        reserved = reserved || [name hasPrefix:prefix];
    }
    return reserved ? NSLocalizedString(@"This name is reserved; choose "
                                        @"another one.", nil)
                    : nil;
}

+ (NSString *)problemWithPassword:(NSString *)password
{
    if (password.length < kPasswordMinimum) {
        return NSLocalizedString(@"The password needs at least 8 characters.",
                                 nil);
    }
    if ([password lengthOfBytesUsingEncoding:NSUTF8StringEncoding]
        > kPasswordMaximum) {
        return NSLocalizedString(@"The password is too long.", nil);
    }
    // The tools read one line from standard input.
    if ([password rangeOfCharacterFromSet:
                      [NSCharacterSet newlineCharacterSet]].location
        != NSNotFound) {
        return NSLocalizedString(@"The password must be a single line.", nil);
    }
    return nil;
}

+ (NSUInteger)minimumDisksForLayout:(NSString *)layout
{
    if ([layout isEqualToString:kDUZFSLayoutMirror]) {
        return 2;
    }
    if ([layout isEqualToString:kDUZFSLayoutParity1]) {
        return 3;
    }
    if ([layout isEqualToString:kDUZFSLayoutParity2]) {
        return 4;
    }
    if ([layout isEqualToString:kDUZFSLayoutParity3]) {
        return 5;
    }
    return 1;
}

+ (unsigned long long)usableBytesForLayout:(NSString *)layout
                                 diskSizes:(NSArray<NSNumber *> *)sizes
{
    if (sizes.count < [self minimumDisksForLayout:layout]) {
        return 0;
    }
    unsigned long long smallest = ULLONG_MAX;
    unsigned long long sum = 0;
    for (NSNumber *size in sizes) {
        smallest = MIN(smallest, size.unsignedLongLongValue);
        sum += size.unsignedLongLongValue;
    }
    if ([layout isEqualToString:kDUZFSLayoutStripe]) {
        return sum;
    }
    if ([layout isEqualToString:kDUZFSLayoutMirror]) {
        return smallest;
    }
    NSUInteger parity = [layout isEqualToString:kDUZFSLayoutParity3] ? 3
        : ([layout isEqualToString:kDUZFSLayoutParity2] ? 2 : 1);
    return smallest * (sizes.count - parity);
}

@end
