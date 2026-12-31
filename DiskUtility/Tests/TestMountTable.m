/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which mounts have to go before a device may be checked or written, and the
 * loop that removes them. Tables are written out here, so no disk and no root
 * are needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DUMountTable.h"
#import "DUProcessRunner.h"
#import "DUErrors.h"

static DUMount *M(NSString *source, NSString *point, NSString *type,
                  NSDictionary *aliases, NSArray *processes)
{
    DUMount *mount = [[DUMount alloc] init];
    mount.source = source;
    mount.mountPoint = point;
    mount.filesystemType = type;
    mount.devices = [DUMountTable devicesForSource:source
                                        mountPoint:point
                                    filesystemType:type
                                           aliases:aliases ?: @{}
                                      commandLines:processes ?: @[]];
    return mount;
}

static NSArray *Points(NSArray *mounts)
{
    return [mounts valueForKey:@"mountPoint"];
}

static NSArray *Targets(NSArray *table, NSArray *nodes)
{
    return Points([DUMountTable mountsOfNodes:nodes inTable:table]);
}

static DUProcessResult *Exit(int status, NSString *message)
{
    return [DUProcessResult resultWithStandardOutput:@""
                                       standardError:message
                                   terminationStatus:status
                                      exitedNormally:YES
                                            timedOut:NO
                                        wasCancelled:NO];
}

int main(void)
{
    @autoreleasepool {
        START_SET("which mounts belong to a device")
        NSArray *table = @[
            M(@"/dev/sda2", @"/", @"ext4", nil, nil),
            M(@"/dev/da1p1", @"/media/a", @"ufs", nil, nil),
            M(@"tmpfs", @"/media/a/tmp", @"tmpfs", nil, nil),
            M(@"/dev/da10p1", @"/media/ten", @"ufs", nil, nil),
            M(@"/dev/da1s1a", @"/media/s", @"ufs", nil, nil),
            M(@"/dev/sdb1", @"/media/b", @"fuseblk", nil, nil),
            M(@"/dev/sdb1", @"/srv/bind", @"fuseblk", nil, nil),
            M(@"/dev/sd1a", @"/media/bsd", @"ffs", nil, nil),
        ];
        PASS_EQUAL(Targets(table, @[ @"/dev/da1p1" ]),
                   (@[ @"/media/a/tmp", @"/media/a" ]),
                   "mounts inside the volume go first");
        PASS_EQUAL([NSSet setWithArray:Targets(table, @[ @"/dev/da1" ])],
                   ([NSSet setWithObjects:@"/media/a/tmp", @"/media/a",
                                          @"/media/s", nil]),
                   "a whole disk takes its partitions and slices, not da10's");
        PASS_EQUAL([NSSet setWithArray:Targets(table, @[ @"/dev/sdb" ])],
                   ([NSSet setWithObjects:@"/media/b", @"/srv/bind", nil]),
                   "every place a FUSE block device is mounted");
        PASS_EQUAL(Targets(table, @[ @"/dev/sd1" ]), (@[ @"/media/bsd" ]),
                   "BSD disklabel partitions belong to their disk");
        PASS_EQUAL(Targets(table, @[ @"/dev/sdc" ]), @[],
                   "an unused disk has nothing to unmount");
        END_SET("which mounts belong to a device")

        START_SET("sources that do not name the node")
        NSDictionary *labels = @{ @"/dev/gpt/data" : @[ @"/dev/da0p1" ] };
        PASS_EQUAL(M(@"/dev/gpt/data", @"/m", @"ufs", labels, nil).devices,
                   (@[ @"/dev/da0p1" ]), "a label is its partition");
        NSArray *processes = @[
            @"/usr/local/bin/ntfs-3g /dev/da1s1 /media/My Disk -o rw",
            @"ntfs-3g /dev/da2s1 /media/My",
        ];
        PASS_EQUAL(M(@"/dev/fuse", @"/media/My Disk", @"fusefs", nil,
                     processes).devices,
                   (@[ @"/dev/da1s1" ]),
                   "a FUSE mount that hides its device is found by its daemon");
        PASS_EQUAL(M(@"fusefs", @"/media/My", @"fuse", nil, processes).devices,
                   (@[ @"/dev/da2s1" ]),
                   "the daemon of another mount point is not mistaken for it");
        PASS_EQUAL(M(@"sshfs", @"/remote", @"fuse.sshfs", nil,
                     processes).devices,
                   @[], "a FUSE mount without a disk has no device");
        END_SET("sources that do not name the node")

        START_SET("unmounting")
        NSMutableArray *live = [NSMutableArray arrayWithObjects:
            M(@"/dev/sdz1", @"/media/x", @"ext4", nil, nil),
            M(@"/dev/sdz1", @"/media/x", @"ext4", nil, nil),
            M(@"tmpfs", @"/media/x/in", @"tmpfs", nil, nil), nil];
        DUMountReader reader = ^NSArray *(NSError **error) {
            return [live copy];
        };
        NSMutableArray *asked = [NSMutableArray array];
        NSError *error = [DUMountTable unmountNodes:@[ @"/dev/sdz" ]
                                             reader:reader
                                          unmounter:^(DUMount *mount) {
            [asked addObject:mount.mountPoint];
            NSUInteger index = [live indexOfObjectIdenticalTo:mount];
            [live removeObjectAtIndex:index];
            return Exit(0, @"");
        }];
        PASS(error == nil && live.count == 0,
             "stacked and nested mounts are all removed");
        PASS_EQUAL(asked.firstObject, @"/media/x/in", "the inner one first");

        [live addObject:M(@"/dev/sdz1", @"/media/x", @"ext4", nil, nil)];
        error = [DUMountTable unmountNodes:@[ @"/dev/sdz1" ]
                                    reader:reader
                                 unmounter:^(DUMount *mount) {
            return Exit(32, @"umount: /media/x: target is busy.");
        }];
        PASS(error != nil && error.code == DUErrorDeviceBusy,
             "a busy volume is reported as busy");

        error = [DUMountTable unmountNodes:@[ @"/dev/sdz1" ]
                                    reader:reader
                                 unmounter:^(DUMount *mount) {
            return Exit(0, @"");
        }];
        PASS(error != nil,
             "an unmounter that only claims success is not believed");

        [live addObject:M(@"/dev/sdz2", @"/", @"ext4", nil, nil)];
        [asked removeAllObjects];
        error = [DUMountTable unmountNodes:@[ @"/dev/sdz" ]
                                    reader:reader
                                 unmounter:^(DUMount *mount) {
            [asked addObject:mount.mountPoint];
            return Exit(0, @"");
        }];
        PASS(error != nil && asked.count == 0,
             "nothing is touched on the disk that holds /");

        error = [DUMountTable unmountNodes:@[ @"/dev/sdz" ]
                                    reader:^NSArray *(NSError **e) {
            if (e != NULL) {
                *e = DUErrorMake(DUErrorUnmountError, @"no table");
            }
            return nil;
        }
                                 unmounter:^(DUMount *mount) {
            return Exit(0, @"");
        }];
        PASS(error != nil, "an unreadable mount table is not an empty one");
        END_SET("unmounting")

        START_SET("the live table")
        NSError *error = nil;
        NSArray *mounts = [DUMountTable currentMounts:&error];
        PASS([Points(mounts) containsObject:@"/"], "the root is listed");
        END_SET("the live table")
    }
    return 0;
}
