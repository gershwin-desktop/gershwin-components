/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The power button read from the input devices (Q396, Q397): which
   devices of /proc/bus/input/devices have KEY_POWER, and draining one, a
   pipe standing in for the device, including one that goes away with a
   release still in it.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBPowerKeyDevice.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>
#ifdef __linux__
#include <linux/input.h>
#endif

static NSString *const Devices =
    @"I: Bus=0019 Vendor=0000 Product=0005 Version=0000\n"
    @"N: Name=\"Lid Switch\"\n"
    @"H: Handlers=event0 \n"
    @"B: PROP=0\n"
    @"B: EV=21\n"
    @"B: SW=1\n"
    @"\n"
    @"I: Bus=0019 Vendor=0000 Product=0001 Version=0000\n"
    @"N: Name=\"Power Button\"\n"
    @"P: Phys=LNXPWRBN/button/input0\n"
    @"H: Handlers=kbd event2 \n"
    @"B: PROP=0\n"
    @"B: EV=3\n"
    @"B: KEY=10000000000000 0\n"
    @"\n"
    @"I: Bus=0003 Vendor=046d Product=c52b Version=0111\n"
    @"N: Name=\"USB Mouse\"\n"
    @"H: Handlers=mouse0 event5 \n"
    @"B: EV=17\n"
    @"B: KEY=ffff0000 0 0 0 0\n"
    @"\n"
    @"I: Bus=0011 Vendor=0001 Product=0001 Version=ab41\n"
    @"N: Name=\"AT Translated Set 2 keyboard\"\n"
    @"H: Handlers=sysrq kbd leds event3 \n"
    @"B: EV=120013\n"
    @"B: KEY=402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe";

#ifdef __linux__
static void Send(int fd, unsigned short type, unsigned short code, int value)
{
    struct input_event event;
    memset(&event, 0, sizeof(event));
    event.type = type;
    event.code = code;
    event.value = value;
    if (write(fd, &event, sizeof(event)) != (ssize_t)sizeof(event)) {
        perror("write");
    }
}
#endif

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("the devices with a power key");
    PASS_EQUAL(MBPowerKeyDeviceNumbers(Devices, 64),
               ([NSArray arrayWithObjects:[NSNumber numberWithInt:2], [NSNumber numberWithInt:3], nil]),
               "the power button and the keyboard, not the lid switch nor the mouse");
    PASS_EQUAL(MBPowerKeyDeviceNumbers(@"I: Bus=0019\nH: Handlers=event7\nB: KEY=100000 0 0 0\n", 32),
               [NSArray arrayWithObject:[NSNumber numberWithInt:7]],
               "words of 32 bits, the last block without an empty line after it");
    PASS([MBPowerKeyDeviceNumbers(@"I: Bus=0019\nH: Handlers=event1\nB: KEY=10000000000000\n", 64)
             count] == 0, "the bit counted from the last word, not the first");
    PASS([MBPowerKeyDeviceNumbers(@"", 64) count] == 0
         && [MBPowerKeyDeviceNumbers(@"garbage\nB: KEY=zz\n\n", 64) count] == 0,
         "nothing from empty or broken text");
    NSMutableString *many = [NSMutableString string];
    for (int i = 0; i < 40; i++) {
        [many appendFormat:@"I: Bus=0019\nH: Handlers=event%d\nB: KEY=10000000000000 0\n\n", i];
    }
    PASS([MBPowerKeyDeviceNumbers(many, 64) count] == MB_POWER_KEY_DEVICES_MAX,
         "at most 16 devices");
    END_SET("the devices with a power key");

#ifdef __linux__
    START_SET("reading a device");
    int ends[2];
    pipe(ends);
    fcntl(ends[0], F_SETFL, O_NONBLOCK);
    NSMutableArray *seen = [NSMutableArray array];
    void (^report)(BOOL) = ^(BOOL pressed) {
        [seen addObject:pressed ? @"press" : @"release"];
    };
    Send(ends[1], EV_KEY, KEY_POWER, 1);
    Send(ends[1], EV_SYN, 0, 0);
    Send(ends[1], EV_KEY, KEY_A, 1);
    Send(ends[1], EV_KEY, KEY_POWER, 2);
    Send(ends[1], EV_KEY, KEY_POWER, 0);
    PASS(MBPowerKeyDeviceDrain(ends[0], POLLIN, report), "a live device stays");
    PASS_EQUAL(seen, ([NSArray arrayWithObjects:@"press", @"release", nil]),
               "press and release of the power key only, no repeats or other keys");
    PASS(MBPowerKeyDeviceDrain(ends[0], POLLIN, report) && [seen count] == 2,
         "an empty device is not waited on");

    [seen removeAllObjects];
    Send(ends[1], EV_KEY, KEY_POWER, 0);
    close(ends[1]);
    struct pollfd fd = { ends[0], POLLIN, 0 };
    poll(&fd, 1, 0);
    PASS((fd.revents & POLLHUP) != 0, "a device that went away reports POLLHUP");
    PASS(!MBPowerKeyDeviceDrain(ends[0], fd.revents, report), "it is given up");
    PASS_EQUAL(seen, [NSArray arrayWithObject:@"release"], "after its waiting release was read");
    PASS(fcntl(ends[0], F_GETFD) == -1 && errno == EBADF, "and it is closed");
    END_SET("reading a device");
#endif

    [pool release];
    return 0;
}
