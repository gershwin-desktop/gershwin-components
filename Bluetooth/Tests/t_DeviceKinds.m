/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BluetoothModels.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("class of device")
    {
        PASS_EQUAL(BluetoothKindName(0x240418, 0), @"Headphones", "audio, minor headphones");
        PASS_EQUAL(BluetoothKindName(0x240404, 0), @"Headset", "audio, minor wearable headset");
        PASS_EQUAL(BluetoothKindName(0x240414, 0), @"Speaker", "audio, minor loudspeaker");
        PASS_EQUAL(BluetoothKindName(0x240408, 0), @"Hands-Free", "audio, minor hands-free");
        PASS_EQUAL(BluetoothKindName(0x200400, 0), @"Audio", "audio without a known minor");
        PASS_EQUAL(BluetoothKindName(0x002540, 0), @"Keyboard", "peripheral, keyboard");
        PASS_EQUAL(BluetoothKindName(0x002580, 0), @"Mouse", "peripheral, pointing device");
        PASS_EQUAL(BluetoothKindName(0x0025c0, 0), @"Keyboard and Mouse", "peripheral, combo");
        PASS_EQUAL(BluetoothKindName(0x002508, 0), @"Peripheral", "peripheral, gamepad has no name");
        PASS_EQUAL(BluetoothKindName(0x7a020c, 0), @"Phone", "smartphone");
        PASS_EQUAL(BluetoothKindName(0x7c010c, 0), @"Computer", "laptop");
        PASS(BluetoothKindName(0, 0) == nil, "nothing known gives no kind");
        PASS(BluetoothKindName(0x001f00, 0) == nil, "uncategorized gives no kind");
    }
    END_SET("class of device")

    START_SET("LE appearance")
    {
        PASS_EQUAL(BluetoothKindName(0, 0x03c1), @"Keyboard", "HID keyboard");
        PASS_EQUAL(BluetoothKindName(0, 0x03c2), @"Mouse", "HID mouse");
        PASS_EQUAL(BluetoothKindName(0, 0x03c4), @"Gamepad", "HID gamepad");
        PASS_EQUAL(BluetoothKindName(0, 0x03c0), @"Peripheral", "generic HID");
        PASS_EQUAL(BluetoothKindName(0, 0x0941), @"Headphones", "LE audio headphones");
        PASS_EQUAL(BluetoothKindName(0, 0x00c1), @"Watch", "sports watch");
        PASS_EQUAL(BluetoothKindName(0x240418, 0x03c2), @"Headphones",
                   "a class of device wins over the appearance");
        PASS(BluetoothKindName(0, 0x0c40) == nil, "an unknown category gives no kind");
    }
    END_SET("LE appearance")

    START_SET("list title")
    {
        BluetoothDevice *d = [[[BluetoothDevice alloc] init] autorelease];
        [d setAddress:@"10:CE:02:6F:A6:8A"];
        [d setName:@"Echo Show 5"];
        PASS_EQUAL([d listTitle], @"Echo Show 5 (10:CE:02:6F:A6:8A)", "a named device shows name and address");
        [d setNameTruncated:YES];
        PASS_EQUAL([d listTitle], @"Echo Show 5... (10:CE:02:6F:A6:8A)", "a cut name says so");
        [d setAddress:@"0D:35:D4:71:65:BE/random"];
        [d setName:nil];
        [d setNameTruncated:NO];
        PASS_EQUAL([d listTitle], @"0D:35:D4:71:65:BE/random", "an unnamed device shows its address once");
        [d setBatteryPercent:64];
        PASS_EQUAL([d listTitle], @"0D:35:D4:71:65:BE/random, battery 64%", "a known battery level is shown");
        [d setName:@"MX Keys"];
        PASS_EQUAL([d listTitle], @"MX Keys (0D:35:D4:71:65:BE/random), battery 64%", "after name and address");
        [d setBatteryPercent:0];
        PASS_EQUAL([d listTitle], @"MX Keys (0D:35:D4:71:65:BE/random), battery 0%", "an empty battery is still a level");
        [d setBatteryPercent:-1];
        PASS_EQUAL([d listTitle], @"MX Keys (0D:35:D4:71:65:BE/random)", "an unknown level is not shown");
    }
    END_SET("list title")

    START_SET("menu title")
    {
        BluetoothDevice *d = [[[BluetoothDevice alloc] init] autorelease];
        [d setAddress:@"10:CE:02:6F:A6:8A"];
        [d setName:@"AirPods"];
        PASS_EQUAL([d menuTitle], @"AirPods", "a named device shows only its name");
        [d setBatteryPercent:80];
        PASS_EQUAL([d menuTitle], @"AirPods, battery 80%", "then the battery level");
        [d setNameTruncated:YES];
        PASS_EQUAL([d menuTitle], @"AirPods..., battery 80%", "a cut name says so");
        [d setName:nil];
        [d setBatteryPercent:-1];
        PASS_EQUAL([d menuTitle], @"10:CE:02:6F:A6:8A", "an unnamed device shows its address");
    }
    END_SET("menu title")

    [arp release];
    return 0;
}
