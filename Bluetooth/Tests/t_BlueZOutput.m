/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BlueZOutputParser.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("show")
    {
        NSString *show =
            @"Controller 00:1A:7D:DA:71:13 (public)\n"
            @"\tName: thinkpad\n"
            @"\tAlias: thinkpad\n"
            @"\tClass: 0x007c010c\n"
            @"\tPowered: yes\n"
            @"\tDiscoverable: no\n"
            @"\tPairable: yes\n";
        BluetoothAdapterState *state = [BlueZOutputParser adapterStateFromShowOutput:show];
        PASS(state != nil, "a controller is found");
        PASS([state powered], "powered is read");
        PASS(![state discoverable], "discoverable is read");
        PASS_EQUAL([state address], @"00:1A:7D:DA:71:13", "address is read");
        PASS_EQUAL([state name], @"thinkpad", "name is read");

        PASS([BlueZOutputParser adapterStateFromShowOutput:@"No default controller available\n"] == nil,
             "no controller gives nil");
        PASS([BlueZOutputParser adapterStateFromShowOutput:nil] == nil, "no output gives nil");
    }
    END_SET("show")

    START_SET("devices")
    {
        NSString *list =
            @"Device 11:22:33:44:55:66 Beats Studio\n"
            @"Device AA:BB:CC:DD:EE:FF AA-BB-CC-DD-EE-FF\n"
            @"Device 12:34:56:78:9A:BC  MX Keys: office \n"
            @"Not a device line\n"
            @"Device nonsense name\n";
        NSArray *devices = [BlueZOutputParser devicesFromDeviceLines:list];
        PASS([devices count] == 3, "three devices are read");
        BluetoothDevice *beats = [devices objectAtIndex:0];
        PASS_EQUAL([beats address], @"11:22:33:44:55:66", "address is read");
        PASS_EQUAL([beats name], @"Beats Studio", "a name with spaces is kept whole");
        PASS([[devices objectAtIndex:1] name] == nil, "a name that is the address means no name");
        PASS_EQUAL([[devices objectAtIndex:1] displayName], @"AA:BB:CC:DD:EE:FF",
                   "a device without a name is shown by its address");
        PASS_EQUAL([[devices objectAtIndex:2] name], @"MX Keys: office", "a name with a colon is kept");
    }
    END_SET("devices")

    START_SET("interactive scan")
    {
        NSString *session =
            @"\033[0;94m[bluetooth]\033[0m# scan on\r\n"
            @"Discovery started\n"
            @"[\033[0;92mNEW\033[0m] Device 11:22:33:44:55:66 11-22-33-44-55-66\n"
            @"[\033[0;93mCHG\033[0m] Device 11:22:33:44:55:66 RSSI: -60\n"
            @"[\033[0;93mCHG\033[0m] Device 11:22:33:44:55:66 Name: Speaker\n"
            @"[\033[0;91mDEL\033[0m] Device 22:22:22:22:22:22 Gone\n"
            @"\033[0;94m[bluetooth]\033[0m# devices\r\n"
            @"Device 11:22:33:44:55:66 Speaker\n"
            @"\033[K\033[0;94m[bluetooth]\033[0m# scan off\n";
        NSArray *found = [BlueZOutputParser devicesFromDeviceLines:session];
        PASS([found count] == 1, "a device seen twice is listed once, removed ones not at all");
        PASS_EQUAL([[found lastObject] name], @"Speaker", "the name from \"devices\" wins");
        PASS_EQUAL([BlueZOutputParser stringByRemovingTerminalEscapes:@"\033[0;92mNEW\033[0m\r"], @"NEW",
                   "colors and carriage returns are removed");
    }
    END_SET("interactive scan")

    START_SET("info")
    {
        NSString *info =
            @"Device 11:22:33:44:55:66 (public)\n"
            @"\tName: Beats Studio\n"
            @"\tAlias: Beats Studio\n"
            @"\tClass: 0x00240418\n"
            @"\tIcon: audio-headphones\n"
            @"\tPaired: yes\n"
            @"\tBonded: yes\n"
            @"\tTrusted: no\n"
            @"\tConnected: yes\n"
            @"\tUUID: Audio Sink                (0000110b-0000-1000-8000-00805f9b34fb)\n"
            @"\tUUID: A/V Remote Control        (0000110e-0000-1000-8000-00805f9b34fb)\n";
        NSDictionary *props = [BlueZOutputParser propertiesFromInfoOutput:info];
        PASS_EQUAL([props objectForKey:@"UUID"], @"Audio Sink                (0000110b-0000-1000-8000-00805f9b34fb)",
                   "the first of a repeated key is kept");
        BluetoothDevice *d = [[[BluetoothDevice alloc] init] autorelease];
        [BlueZOutputParser applyInfoProperties:props toDevice:d];
        PASS([d paired] && [d connected] && ![d trusted], "paired, connected and trusted are read");
        PASS_EQUAL([d name], @"Beats Studio", "the name is read");
        PASS([d kind] != nil, "the class gives a kind");
        PASS([d batteryPercent] == -1, "no battery line, no battery");

        BluetoothDevice *mouse = [[[BluetoothDevice alloc] init] autorelease];
        [BlueZOutputParser applyInfoProperties:[BlueZOutputParser propertiesFromInfoOutput:
                                                @"\tBattery Percentage: 0x5a (90)\n"]
                                      toDevice:mouse];
        PASS([mouse batteryPercent] == 90, "the battery percentage is read from its decimal");
        BluetoothDevice *older = [[[BluetoothDevice alloc] init] autorelease];
        [BlueZOutputParser applyInfoProperties:[BlueZOutputParser propertiesFromInfoOutput:
                                                @"\tBattery Percentage: 0x5a\n"]
                                      toDevice:older];
        PASS([older batteryPercent] == 90, "or from the hexadecimal alone");

        BluetoothDevice *bonded = [[[BluetoothDevice alloc] init] autorelease];
        [BlueZOutputParser applyInfoProperties:[NSDictionary dictionaryWithObjectsAndKeys:
                                                @"no", @"Paired", @"yes", @"Bonded", nil]
                                      toDevice:bonded];
        PASS([bonded paired], "a bonded device counts as paired");
    }
    END_SET("info")

    [arp release];
    return 0;
}
