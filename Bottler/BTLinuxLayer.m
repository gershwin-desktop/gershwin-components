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

NSArray *BTLinuxLayerLibraries(void)
{
    /* The loader and C library, the X11 of winex11.so, and FreeType, without
     * which Wine draws no text. */
    return @[@"ld-linux-x86-64.so.2", @"libc.so.6", @"libX11.so.6", @"libXext.so.6", @"libfreetype.so.6"];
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

NSArray *BTLinuxLayerMissingLibraries(NSString *root)
{
    /* Where Debian and Devuan, and the Red Hat roots of the FreeBSD ports,
     * keep them. */
    NSArray *folders = @[@"lib64", @"usr/lib64", @"lib/x86_64-linux-gnu", @"usr/lib/x86_64-linux-gnu"];
    NSFileManager *files = [NSFileManager defaultManager];
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *library in BTLinuxLayerLibraries()) {
        BOOL found = NO;
        for (NSString *folder in folders) {
            NSString *path = [[root stringByAppendingPathComponent:folder] stringByAppendingPathComponent:library];
            /* A link that leads nowhere does not count. */
            if ([files fileExistsAtPath:path]) {
                found = YES;
                break;
            }
        }
        if (!found) {
            [missing addObject:library];
        }
    }
    return missing;
}

NSString *BTLinuxLayerProblem(void)
{
#if defined(__linux__) && defined(__x86_64__)
    return nil;
#elif defined(__FreeBSD__) && defined(__x86_64__)
    NSString *root = BTLinuxLayerRoot();
    if (root == nil) {
        return NSLocalizedString(@"Windows programs need the Linux compatibility of this computer, which is not turned on. Install a Linux runtime with Install Devuan Runtime, then try again.", @"Error");
    }
    NSArray *missing = BTLinuxLayerMissingLibraries(root);
    if ([missing count] > 0) {
        return [NSString stringWithFormat:NSLocalizedString(@"The Linux runtime in %@ lacks what Windows programs need: %@. Install a Linux runtime with Install Devuan Runtime, or add these libraries to it, then try again.", @"Error"),
            root, [missing componentsJoinedByString:@", "]];
    }
    return nil;
#else
    return NSLocalizedString(@"Windows programs cannot be used on this kind of computer yet.", @"Error");
#endif
}
