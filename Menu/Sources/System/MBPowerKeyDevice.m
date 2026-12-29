/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBPowerKeyDevice.h"

#include <fcntl.h>
#include <poll.h>
#include <unistd.h>
#ifdef __linux__
#include <linux/input.h>
#endif

/* KEY_POWER of the kernel's input codes, also where the header is absent. */
static const NSUInteger MBKeyPower = 116;

NSArray *MBPowerKeyDeviceNumbers(NSString *devices, NSUInteger bitsPerWord)
{
    NSMutableArray *numbers = [NSMutableArray array];
    BOOL hasPower = NO;
    NSInteger event = -1;
    /* A device's block ends with an empty line; the last may lack it. */
    for (NSString *line in [[devices stringByAppendingString:@"\n\n"] componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"I:"]) {
            hasPower = NO;
            event = -1;
        } else if ([line hasPrefix:@"B: KEY="]) {
            NSArray *words = [[[line substringFromIndex:7]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                componentsSeparatedByString:@" "];
            NSUInteger index = MBKeyPower / bitsPerWord;
            if (index < [words count]) {
                NSString *word = words[[words count] - 1 - index];
                unsigned long long bits = strtoull([word UTF8String], NULL, 16);
                hasPower = (bits >> (MBKeyPower % bitsPerWord)) & 1;
            }
        } else if ([line hasPrefix:@"H: Handlers="]) {
            for (NSString *handler in [[line substringFromIndex:12] componentsSeparatedByString:@" "]) {
                if ([handler hasPrefix:@"event"] && [handler length] > 5) {
                    event = [[handler substringFromIndex:5] integerValue];
                }
            }
        } else if ([line length] == 0) {
            if (hasPower && event >= 0 && [numbers count] < MB_POWER_KEY_DEVICES_MAX) {
                [numbers addObject:@(event)];
            }
            hasPower = NO;
            event = -1;
        }
    }
    return numbers;
}

NSArray *MBPowerKeyDeviceOpenAll(void)
{
    NSMutableArray *fds = [NSMutableArray array];
#ifdef __linux__
    NSString *devices = [NSString stringWithContentsOfFile:@"/proc/bus/input/devices"
                                                  encoding:NSUTF8StringEncoding error:NULL];
    for (NSNumber *number in MBPowerKeyDeviceNumbers(devices ?: @"", sizeof(long) * 8)) {
        NSString *path = [NSString stringWithFormat:@"/dev/input/event%@", number];
        int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
        if (fd >= 0) {
            [fds addObject:@(fd)];
        }
    }
#endif
    return fds;
}

BOOL MBPowerKeyDeviceDrain(int fd, short revents, void (^report)(BOOL pressed))
{
#ifdef __linux__
    if (revents & (POLLIN | POLLHUP | POLLERR)) {
        struct input_event event;
        while (read(fd, &event, sizeof(event)) == (ssize_t)sizeof(event)) {
            if (event.type == EV_KEY && event.code == MBKeyPower && (event.value == 0 || event.value == 1)) {
                report(event.value == 1);
            }
        }
    }
#endif
    if (revents & (POLLHUP | POLLERR | POLLNVAL)) {
        if (!(revents & POLLNVAL)) {
            close(fd);
        }
        return NO;
    }
    return YES;
}
