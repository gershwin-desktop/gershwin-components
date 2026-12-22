/* t_Volumes.m - which mounted file systems are offered as disks: no
 * system bookkeeping mounts, network shares, tiny boot partitions or
 * doubles; the home folder's disk first.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include <sys/statvfs.h>
#include "STVolumes.h"

static NSString * const kToolDescription = @"Choosing the disks to offer";

#define GB (1000ull * 1000ull * 1000ull)

static st_mount mount_of(const char *device, const char *path, const char *type, uint64_t total, uint64_t dev)
{
    st_mount m;
    memset(&m, 0, sizeof m);
    snprintf(m.device, sizeof m.device, "%s", device);
    snprintf(m.path, sizeof m.path, "%s", path);
    snprintf(m.type, sizeof m.type, "%s", type);
    m.total = total;
    m.available = total / 2;
    m.dev = dev;
    return m;
}

static int offered(const char *device, const char *path, const char *type, uint64_t total)
{
    st_mount m = mount_of(device, path, type, total, 1);
    return st_volume_is_offered(&m);
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    PASS(offered("/dev/sda2", "/", "ext4", 500 * GB), "the system disk is offered");
    PASS(offered("tank/home", "/home", "zfs", 900 * GB), "a ZFS data set is offered");
    PASS(offered("/dev/ada0p2", "/", "ufs", 250 * GB), "a UFS disk is offered");
    PASS(offered("/dev/sd0a", "/", "ffs", 250 * GB), "an FFS disk is offered");
    PASS(offered("/dev/sdb1", "/media/user/USB STICK", "vfat", 32 * GB), "a USB stick is offered");
    PASS(offered("/dev/nvme0n1p3", "/data", "btrfs", 2000 * GB), "a Btrfs disk is offered");

    PASS(!offered("proc", "/proc", "proc", 0), "/proc is not");
    PASS(!offered("sysfs", "/sys", "sysfs", 0), "/sys is not");
    PASS(!offered("udev", "/dev", "devtmpfs", 8 * GB), "/dev is not");
    PASS(!offered("tmpfs", "/run", "tmpfs", 4 * GB), "a memory disk is not");
    PASS(!offered("devfs", "/dev", "devfs", 0), "devfs is not");
    PASS(!offered("server:/export", "/mnt/nfs", "nfs", 4000 * GB), "an NFS share is not");
    PASS(!offered("//nas/share", "/mnt/nas", "cifs", 4000 * GB), "a Windows share is not");
    PASS(!offered("user@host:", "/mnt/ssh", "fuse.sshfs", 4000 * GB), "an SSH share is not");
    PASS(!offered("/dev/sda1", "/boot/efi", "vfat", GB / 2), "a small boot partition is not");
    PASS(!offered("/dev/loop3", "/snap/core/123", "squashfs", 2 * GB), "a read-only package image is not");
    PASS(!offered("overlay", "/var/lib/docker/overlay2/x/merged", "overlay", 500 * GB),
         "a container's file system is not");
    PASS(!offered("cgroup2", "/sys/fs/cgroup", "cgroup2", 0), "control groups are not");

    st_mount list[8];
    size_t n = 0;
    list[n++] = mount_of("/dev/sda2", "/", "ext4", 500 * GB, 10);
    list[n++] = mount_of("proc", "/proc", "proc", 0, 11);
    list[n++] = mount_of("/dev/sdb1", "/media/user/Backup", "ext4", 1000 * GB, 12);
    list[n++] = mount_of("/dev/sdc1", "/home", "xfs", 2000 * GB, 13);
    list[n++] = mount_of("/dev/sda2", "/var/chroot/bind", "ext4", 500 * GB, 10);
    list[n++] = mount_of("/dev/sdc1", "/home/user/also-home", "xfs", 2000 * GB, 13);
    n = st_volumes_filter(list, n, "/home/user");
    PASS(n == 3, "three disks remain (%zu)", n);
    PASS(n == 3 && strcmp(list[0].path, "/home") == 0, "the home folder's disk comes first");
    PASS(n == 3 && strcmp(list[1].path, "/") == 0 && strcmp(list[2].path, "/media/user/Backup") == 0,
         "the others follow by place, each once");

    /* df counts used space as the blocks not free and available space as
     * what an ordinary user may still write; the blocks kept back for the
     * system are neither.  An almost empty disk of 1000 blocks with 50
     * reserved: */
    st_mount sized;
    memset(&sized, 0, sizeof sized);
    st_mount_set_sizes(&sized, 1000, 900, 850, 4096);
    PASS(sized.total == 1000ull * 4096, "the size is all blocks");
    PASS(sized.used == 100ull * 4096, "used is the blocks not free, as df says (%llu)",
         (unsigned long long)sized.used);
    PASS(sized.available == 850ull * 4096, "available is what a user may still write");
    st_mount_set_sizes(&sized, 1000, 0, 0, 512);
    PASS(sized.used == 1000ull * 512 && sized.available == 0, "a full disk is all used");

    size_t real = 0;
    st_mount *mounts = st_volumes_read(&real);
    for (size_t i = 0; i < real; i++) {
        struct statvfs vfs;
        if (mounts[i].total > 0 && statvfs(mounts[i].path, &vfs) == 0) {
            uint64_t unit = vfs.f_frsize ? (uint64_t)vfs.f_frsize : (uint64_t)vfs.f_bsize;
            uint64_t used = ((uint64_t)vfs.f_blocks - (uint64_t)vfs.f_bfree) * unit;
            uint64_t slack = 64ull * 1024 * 1024;
            PASS(mounts[i].used + slack >= used && mounts[i].used <= used + slack,
                 "%s: used matches df", mounts[i].path);
            break;
        }
    }
    free(mounts);
    mounts = st_volumes_read(&real);
    PASS(mounts != NULL && real > 0, "the system's mount table is read (%zu mounts)", real);
    size_t kept = st_volumes_filter(mounts, real, getenv("HOME") ? getenv("HOME") : "/");
    PASS(kept <= real, "and filtered (%zu kept)", kept);
    free(mounts);

    /* the disk a scanned folder is on, for the bar of kinds */
    uint64_t total = 0, available = 0;
    PASS(st_volume_space("/", &total, &available) == 0 && total > 0 && available <= total,
         "the space of the disk holding a folder is read");
    total = available = 7;
    PASS(st_volume_space("/no/such/folder/here", &total, &available) != 0 && total == 0 && available == 0,
         "a missing folder has no space");

    [arp release];
    return 0;
}
