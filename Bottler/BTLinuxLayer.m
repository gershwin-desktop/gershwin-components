/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLinuxLayer.h"

#include <string.h>
#include <sys/types.h>
#if defined(__FreeBSD__)
#include <sys/sysctl.h>
#endif

static BOOL hostIsNextBSD(void)
{
#if defined(__FreeBSD__)
    /* NextBSD reports itself as FreeBSD, so the kernel's name tells them apart. */
    char name[64];
    size_t size = sizeof(name);
    return sysctlbyname("kern.ostype", name, &size, NULL, 0) == 0 && strcmp(name, "NextBSD") == 0;
#else
    return NO;
#endif
}

BOOL BTLinuxLayerPIEBaseCollides(unsigned long long base)
{
    /* Where the reservation of wine-preloader ends. */
    return base < 0x67ef0000ULL;
}

BOOL BTLinuxLayerRuns32BitPrograms(void)
{
    return !hostIsNextBSD();
}

BOOL BTLinuxLayerHasProc(NSString *root)
{
    return [[NSFileManager defaultManager] fileExistsAtPath:[root stringByAppendingPathComponent:@"proc/self/fd"]];
}

NSArray *BTLinuxLayerPreparation(void)
{
    NSMutableArray *commands = [NSMutableArray array];
#if defined(__FreeBSD__) && defined(__x86_64__)
    unsigned long base = 0;
    size_t size = sizeof(base);
    if (hostIsNextBSD() && sysctlbyname("kern.elf64.pie_base", &base, &size, NULL, 0) == 0
        && BTLinuxLayerPIEBaseCollides(base)) {
        /* The second line keeps the setting after a restart. */
        [commands addObject:@[@"/bin/sh", @"-c",
            @"setting=kern.elf64.pie_base=0x555555554000; /sbin/sysctl $setting && echo $setting >> /etc/sysctl.conf"]];
    }
#endif
    return commands;
}

NSString *BTLinuxLayerRoot(void)
{
#if defined(__FreeBSD__)
    /* The sysctl exists only while the linux64 module is loaded. */
    char path[1024];
    size_t size = sizeof(path);
    if (sysctlbyname("compat.linux.emul_path", path, &size, NULL, 0) != 0 || size == 0) {
        return nil;
    }
    path[sizeof(path) - 1] = '\0';
    return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)];
#else
    return nil;
#endif
}

NSString *BTLinuxLayerProblem(void)
{
#if defined(__linux__) && defined(__x86_64__)
    return nil;
#elif defined(__FreeBSD__) && defined(__x86_64__)
    NSString *root = BTLinuxLayerRoot();
    if (root == nil) {
        return NSLocalizedString(@"Windows programs need the Linux compatibility of this computer, which is not turned on.", @"Error");
    }
    if (!BTLinuxLayerHasProc(root)) {
        return [NSString stringWithFormat:NSLocalizedString(@"Windows programs cannot run because %@ is not mounted.", @"Error with a folder"),
            [root stringByAppendingPathComponent:@"proc"]];
    }
    return nil;
#else
    return NSLocalizedString(@"Windows programs cannot be used on this kind of computer yet.", @"Error");
#endif
}
