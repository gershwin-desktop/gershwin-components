/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuProcessLiveness.h"

#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>
#if defined(__NetBSD__)
#include <sys/param.h>
#include <sys/sysctl.h>
#include <sys/proc.h>
#endif
#if defined(__FreeBSD__)
#include <sys/param.h>
#include <sys/sysctl.h>
#include <sys/user.h>
#include <sys/proc.h>
#endif

char MenuProcStatState(NSString *statLine)
{
    NSRange close = [statLine rangeOfString:@")" options:NSBackwardsSearch];
    if (close.location == NSNotFound) {
        return 0;
    }
    NSString *rest = [statLine substringFromIndex:NSMaxRange(close)];
    rest = [rest stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([rest length] == 0) {
        return 0;
    }
    return (char)[rest characterAtIndex:0];
}

static BOOL ProcessIsZombie(pid_t pid)
{
#if defined(__linux__)
    NSString *path = [NSString stringWithFormat:@"/proc/%d/stat", (int)pid];
    NSString *line = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    return MenuProcStatState(line) == 'Z';
#elif defined(__FreeBSD__)
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)pid };
    struct kinfo_proc kp;
    size_t len = sizeof(kp);
    if (sysctl(mib, 4, &kp, &len, NULL, 0) == 0 && len == sizeof(kp)) {
        return kp.ki_stat == SZOMB;
    }
    return NO;
#elif defined(__NetBSD__)
    struct kinfo_proc2 kp;
    size_t len = sizeof(kp);
    int mib[6] = { CTL_KERN, KERN_PROC2, KERN_PROC_PID, (int)pid, (int)sizeof(kp), 1 };
    if (sysctl(mib, 6, &kp, &len, NULL, 0) == 0 && len == sizeof(kp)) {
        return kp.p_realstat == SZOMB;
    }
    return NO;
#else
    /* No cheap way to tell here; such a process counts as alive until it
       is reaped, as it did before. */
    (void)pid;
    return NO;
#endif
}

BOOL MenuProcessIsAlive(pid_t pid)
{
    if (pid <= 0) {
        return NO;
    }
    /* EPERM: it runs, but belongs to someone else. */
    if (kill(pid, 0) == -1 && errno != EPERM) {
        return NO;
    }
    return !ProcessIsZombie(pid);
}

pid_t MenuProcessNamedByWindow(pid_t pid)
{
#if defined(__linux__)
    char path[64];
    char executable[2];
    snprintf(path, sizeof(path), "/proc/%d/exe", (int)pid);
    return pid > 0 && readlink(path, executable, sizeof(executable)) > 0 ? pid : 0;
#else
    /* Only Linux gives a process a second number in a container. */
    return pid;
#endif
}
