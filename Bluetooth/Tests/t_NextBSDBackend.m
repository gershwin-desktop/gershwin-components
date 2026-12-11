/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NextBSDBluetoothBackend.h"
#include <unistd.h>

/* Drives the NextBSD backend against fake-bluetooth.sh, which prints what
   bluetooth(8) prints, so the whole conversation with the tool (verbs,
   exit statuses, the pairing prompt) is checked without NextBSD. */

static NSString *stateDir;

static NSString *readState(NSString *name)
{
    NSString *text = [NSString stringWithContentsOfFile:[stateDir stringByAppendingPathComponent:name]
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    return text ?: @"";
}

static NSString *lastCall(void)
{
    NSArray *lines = [[readState(@"calls") stringByTrimmingCharactersInSet:
                       [NSCharacterSet newlineCharacterSet]] componentsSeparatedByString:@"\n"];
    return [lines lastObject];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tool = [[fm currentDirectoryPath] stringByAppendingPathComponent:@"fake-bluetooth.sh"];
    stateDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat:@"t_NextBSDBackend.%d", getpid()]];
    [fm createDirectoryAtPath:stateDir withIntermediateDirectories:YES attributes:nil error:NULL];
    /* The backend passes on the environment the process started with, so
       the state directory reaches the fake through a wrapper. */
    NSString *wrapper = [stateDir stringByAppendingPathComponent:@"bluetooth"];
    [[NSString stringWithFormat:@"#!/bin/sh\nFAKE_BLUETOOTH_DIR='%@' exec '%@' \"$@\"\n", stateDir, tool]
        writeToFile:wrapper atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [fm setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                  forKey:NSFilePosixPermissions]
         ofItemAtPath:wrapper error:NULL];

    NextBSDBluetoothBackend *backend = [[[NextBSDBluetoothBackend alloc] initWithToolPath:wrapper] autorelease];

    START_SET("adapter and lists")
    {
        PASS([backend toolsInstalled], "the tool is found");
        PASS(![backend toolsInstallable], "it is part of the base system, not a package");
        BluetoothAdapterState *state = [backend adapterState];
        PASS(state != nil && [state powered] && ![state discoverable], "the adapter state is read");
        PASS([[backend knownDevices] count] == 0, "nothing is paired yet");

        NSArray *found = [backend scanForDevices:12];
        PASS([found count] == 3, "the scan finds three devices");
        PASS_EQUAL([(BluetoothDevice *)[found objectAtIndex:2] name], @"Long name of device 66:66:66:66:66:66",
                   "a name the scan table cut is completed with \"device\"");
        PASS([readState(@"calls") rangeOfString:@"scan -t 12\n"].location != NSNotFound,
             "the scan time is passed on");
        PASS_EQUAL([(BluetoothDevice *)[found objectAtIndex:0] kind], @"Mouse", "with their kinds");

        PASS([backend setPowered:NO] && [lastCall() isEqualToString:@"power off"], "power off");
        PASS([backend setDiscoverable:YES] && [lastCall() isEqualToString:@"discoverable on"], "discoverable on");
    }
    END_SET("adapter and lists")

    START_SET("pairing")
    {
        BluetoothPairingStep *step = [backend pairDevice:@"11:11:11:11:11:11"];
        PASS([step state] == BluetoothPairingSucceeded, "a device with nothing to compare pairs at once");
        PASS_EQUAL(lastCall(), @"pair 11:11:11:11:11:11 --no-prompt", "the tool is told not to ask");

        step = [backend pairDevice:@"22:22:22:22:22:22"];
        PASS([step state] == BluetoothPairingNeedsAnswer
             && [step method] == BluetoothPairingMethodNumericComparison
             && [[step passkey] isEqualToString:@"042917"],
             "a number to compare is handed to the pane");
        step = [backend continuePairingWithDevice:@"22:22:22:22:22:22" step:step reply:@"yes"];
        PASS([step state] == BluetoothPairingSucceeded, "the yes finishes the pairing");
        PASS([readState(@"calls") rangeOfString:@"confirm 22:22:22:22:22:22 yes\n"].location != NSNotFound,
             "the answer goes through confirm");

        step = [backend pairDevice:@"33:33:33:33:33:33"];
        PASS([step state] == BluetoothPairingWaitingForDevice && [[step passkey] isEqualToString:@"123456"],
             "a passkey to type on the device is shown, not asked");
        step = [backend continuePairingWithDevice:@"33:33:33:33:33:33" step:step reply:nil];
        PASS([step state] == BluetoothPairingSucceeded, "and the pairing is followed to its end");
        PASS([readState(@"calls") rangeOfString:@"confirm 33"].location == NSNotFound,
             "without answering anything");

        step = [backend pairDevice:@"55:55:55:55:55:55"];
        PASS([step method] == BluetoothPairingMethodPIN, "a PIN is asked for");
        NSDate *start = [NSDate date];
        step = [backend continuePairingWithDevice:@"55:55:55:55:55:55" step:step reply:@"no"];
        PASS([step state] == BluetoothPairingFailed && [[step message] isEqualToString:@"Pairing cancelled"],
             "cancelling refuses the pairing");
        PASS_EQUAL(readState(@"answer"), @"no\n", "and the device is told no, not left waiting");
        PASS([[NSDate date] timeIntervalSinceDate:start] < 5.0, "without waiting for it");

        step = [backend pairDevice:@"55:55:55:55:55:55"];
        step = [backend continuePairingWithDevice:@"55:55:55:55:55:55" step:step reply:@"1234"];
        PASS([step state] == BluetoothPairingFailed && [[step message] isEqualToString:@"Pairing timed out"],
             "a wrong PIN that never pairs ends when the prompt expires");

        step = [backend pairDevice:@"44:44:44:44:44:44"];
        PASS([step state] == BluetoothPairingFailed && [[step message] isEqualToString:@"Pairing rejected"],
             "a rejection says so");

        NSArray *paired = [backend knownDevices];
        PASS([paired count] == 3, "three devices are paired now");
        PASS([[paired objectAtIndex:0] paired] && [[paired objectAtIndex:0] trusted],
             "listed as paired, with auto-connect");
        PASS_EQUAL([[paired objectAtIndex:0] name], @"Long name of device 11:11:11:11:11:11",
                   "with the whole name, not the one the list cut");
        PASS(![[paired objectAtIndex:0] nameTruncated], "which is known to be whole");

        [backend adapterState];
        [@"" writeToFile:[stateDir stringByAppendingPathComponent:@"calls"] atomically:NO
                encoding:NSUTF8StringEncoding error:NULL];
        paired = [backend knownDevices];
        PASS_EQUAL(readState(@"calls"), @"list\n", "polling again asks for no names it already has");
        PASS([[paired objectAtIndex:0] batteryPercent] == 64, "and takes the battery from \"status\"");
        PASS([[paired objectAtIndex:1] batteryPercent] == -1, "a disconnected device shows none");
    }
    END_SET("pairing")

    START_SET("device actions")
    {
        PASS_EQUAL([backend connectDevice:@"11:11:11:11:11:11"], @"Could not connect to 11:11:11:11:11:11",
                   "a failed connection says why");
        PASS([backend disconnectDevice:@"11:11:11:11:11:11"] == nil, "disconnect");
        PASS([backend setDevice:@"11:11:11:11:11:11" trusted:NO] == nil
             && [lastCall() isEqualToString:@"autoconnect 11:11:11:11:11:11 off"],
             "trust maps to auto-connect");
        PASS([backend removeDevice:@"11:11:11:11:11:11"] == nil
             && [lastCall() isEqualToString:@"unpair 11:11:11:11:11:11"],
             "remove maps to unpair");
    }
    END_SET("device actions")

    START_SET("service down")
    {
        NSString *flag = [stateDir stringByAppendingPathComponent:@"down"];
        [@"" writeToFile:flag atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        BluetoothAdapterState *s = [backend adapterState];
        PASS(s != nil && [s unavailableReason] != nil, "an unreachable bluetoothd is reported");
        PASS([[s unavailableReason] rangeOfString:@"service is not running"].location != NSNotFound,
             "as the service not running");
        PASS_EQUAL([backend connectDevice:@"11:11:11:11:11:11"], @"The Bluetooth service is not running",
                   "and actions say the same");
        [fm removeItemAtPath:flag error:NULL];

        flag = [stateDir stringByAppendingPathComponent:@"died"];
        [@"" writeToFile:flag atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        s = [backend adapterState];
        PASS([s unavailableReason] != nil, "a daemon that died during the call counts as not running");
        [fm removeItemAtPath:flag error:NULL];

        flag = [stateDir stringByAppendingPathComponent:@"nocontroller"];
        [@"" writeToFile:flag atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        PASS([backend adapterState] == nil, "a running daemon without a controller means no adapter");
        [fm removeItemAtPath:flag error:NULL];

        s = [backend adapterState];
        PASS(s != nil && [s unavailableReason] == nil && [s powered], "and with the daemon back all is well");
    }
    END_SET("service down")

    START_SET("missing tool")
    {
        NextBSDBluetoothBackend *none = [[[NextBSDBluetoothBackend alloc]
                                          initWithToolPath:@"/nonexistent/bluetooth"] autorelease];
        PASS(![none toolsInstalled], "a missing tool is noticed");
        PASS([none adapterState] == nil, "and gives no adapter");
        PASS([[none knownDevices] count] == 0, "and no devices");
    }
    END_SET("missing tool")

    [fm removeItemAtPath:stateDir error:NULL];
    [arp release];
    return 0;
}
