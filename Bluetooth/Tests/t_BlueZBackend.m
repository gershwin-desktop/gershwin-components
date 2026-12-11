/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BlueZBackend.h"
#import "BlueZOutputParser.h"
#include <unistd.h>

/* Drives the BlueZ backend against fake-bluetoothctl.sh, which prints
   bluetoothctl's texts, colors and prompts, so pairing through one live
   session with its agent is checked without BlueZ. */

static NSString *stateDir;

static NSString *readState(NSString *name)
{
    NSString *text = [NSString stringWithContentsOfFile:[stateDir stringByAppendingPathComponent:name]
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    return text ?: @"";
}

static BOOL typed(NSString *line)
{
    return [[readState(@"session") componentsSeparatedByString:@"\n"] containsObject:line];
}

static void forget(void)
{
    [[NSFileManager defaultManager] removeItemAtPath:[stateDir stringByAppendingPathComponent:@"session"]
                                               error:NULL];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tool = [[fm currentDirectoryPath] stringByAppendingPathComponent:@"fake-bluetoothctl.sh"];
    stateDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat:@"t_BlueZBackend.%d", getpid()]];
    [fm createDirectoryAtPath:stateDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *wrapper = [stateDir stringByAppendingPathComponent:@"bluetoothctl"];
    [[NSString stringWithFormat:@"#!/bin/sh\nFAKE_BLUETOOTHCTL_DIR='%@' exec '%@' \"$@\"\n", stateDir, tool]
        writeToFile:wrapper atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [fm setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                  forKey:NSFilePosixPermissions]
         ofItemAtPath:wrapper error:NULL];

    BlueZBackend *backend = [[[BlueZBackend alloc] initWithToolPath:wrapper] autorelease];

    START_SET("session lines")
    {
        NSString *a = @"AA:00:00:00:00:02";
        BluetoothPairingStep *s = [BlueZOutputParser pairingStepFromSessionLine:
                                   @"[agent] Confirm passkey 042917 (yes/no):" device:a];
        PASS([s state] == BluetoothPairingNeedsAnswer && [s method] == BluetoothPairingMethodNumericComparison
             && [[s passkey] isEqualToString:@"042917"], "a passkey to confirm");
        s = [BlueZOutputParser pairingStepFromSessionLine:@"[CHG] Device AA:00:00:00:00:09 Paired: yes" device:a];
        PASS(s == nil, "another device pairing is not this one");
        s = [BlueZOutputParser pairingStepFromSessionLine:
             @"Failed to pair: org.bluez.Error.AlreadyExists" device:a];
        PASS([s state] == BluetoothPairingSucceeded, "a device paired already counts as paired");
        s = [BlueZOutputParser pairingStepFromSessionLine:
             @"Failed to pair: org.bluez.Error.ConnectionAttemptFailed Page Timeout" device:a];
        PASS([s state] == BluetoothPairingFailed
             && [[s message] isEqualToString:@"The device could not be reached"], "an error is said plainly");
        s = [BlueZOutputParser pairingStepFromSessionLine:@"[agent] PIN code: 4711" device:a];
        PASS([s state] == BluetoothPairingWaitingForDevice && [[s passkey] isEqualToString:@"4711"],
             "a PIN to type on a keyboard");
        PASS([BlueZOutputParser pairingStepFromSessionLine:@"Request confirmation" device:a] == nil,
             "the line before a prompt is not the prompt");
    }
    END_SET("session lines")

    START_SET("pairing")
    {
        NSDate *start = [NSDate date];
        BluetoothPairingStep *step = [backend pairDevice:@"AA:00:00:00:00:01"];
        PASS([step state] == BluetoothPairingSucceeded, "a device with nothing to ask pairs at once");
        PASS(typed(@"agent KeyboardDisplay") && typed(@"default-agent"), "after the agent is registered");
        PASS(typed(@"pair AA:00:00:00:00:01") && typed(@"trust AA:00:00:00:00:01"), "and it is trusted");
        PASS([[NSDate date] timeIntervalSinceDate:start] < 5.0, "with no waiting on timers");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:02"];
        PASS([step state] == BluetoothPairingNeedsAnswer
             && [step method] == BluetoothPairingMethodNumericComparison
             && [[step passkey] isEqualToString:@"042917"],
             "a prompt that waits without a newline reaches the pane");
        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:02" step:step reply:@"yes"];
        PASS([step state] == BluetoothPairingSucceeded && typed(@"answer yes"),
             "the answer goes into the same session");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:02"];
        step = [backend cancelPairingWithDevice:@"AA:00:00:00:00:02" step:step];
        PASS([step state] == BluetoothPairingFailed && typed(@"answer no"), "cancelling a comparison says no");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:03"];
        PASS([step method] == BluetoothPairingMethodPIN, "a PIN is asked for");
        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:03" step:step reply:@"1234"];
        PASS([step state] == BluetoothPairingFailed
             && [[step message] isEqualToString:@"Pairing failed: the codes did not match"],
             "a wrong PIN fails with BlueZ's reason");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:03"];
        start = [NSDate date];
        step = [backend cancelPairingWithDevice:@"AA:00:00:00:00:03" step:step];
        PASS([step state] == BluetoothPairingFailed, "cancelling a PIN ends the pairing");
        PASS(!typed(@"answer quit") && !typed(@"answer no"), "without typing anything as the PIN");
        PASS([readState(@"session") hasSuffix:@"eof\n"], "bluetoothctl sees its input end");
        PASS([[NSDate date] timeIntervalSinceDate:start] < 5.0, "and quits at once");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:07"];
        PASS([step method] == BluetoothPairingMethodPasskeyEntry, "a passkey is asked for");
        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:07" step:step reply:@"123456"];
        PASS([step state] == BluetoothPairingSucceeded, "and the right one pairs");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:04"];
        PASS([step state] == BluetoothPairingWaitingForDevice && [[step passkey] isEqualToString:@"123456"],
             "a passkey to type on the device is shown");
        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:04" step:step reply:nil];
        PASS([step state] == BluetoothPairingSucceeded, "shown once, though printed for every key");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:05"];
        PASS([step method] == BluetoothPairingMethodAuthorization && [step service] == nil,
             "accepting the pairing is asked");
        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:05" step:step reply:@"yes"];
        PASS([step method] == BluetoothPairingMethodAuthorization
             && [[step service] isEqualToString:@"0000110d-0000-1000-8000-00805f9b34fb"],
             "then a service to authorize");
        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:05" step:step reply:@"yes"];
        PASS([step state] == BluetoothPairingSucceeded, "and the pairing ends");
        forget();

        step = [backend pairDevice:@"AA:00:00:00:00:06"];
        PASS([step state] == BluetoothPairingFailed
             && [[step message] isEqualToString:@"The device is not available; scan again"],
             "a device that is gone is reported");

        step = [backend continuePairingWithDevice:@"AA:00:00:00:00:06" step:step reply:@"yes"];
        PASS([step state] == BluetoothPairingFailed, "continuing a pairing that ended fails cleanly");

        step = [backend pairDevice:@"AA:00:00:00:00:02"];
        forget();
        [backend shutdown];
        PASS([readState(@"session") hasSuffix:@"eof\n"], "shutting down ends a waiting session");
    }
    END_SET("pairing")

    START_SET("lists")
    {
        NSArray *known = [backend knownDevices];
        PASS([known count] == 5, "the paired devices are listed");
        PASS([[known objectAtIndex:0] paired], "as paired");
        NSArray *found = [backend scanForDevices:1];
        PASS([found count] >= 1, "a scan through the session finds a device");
        PASS(typed(@"scan on") && typed(@"scan off"), "starting and stopping discovery");
    }
    END_SET("lists")

    [fm removeItemAtPath:stateDir error:NULL];
    [arp release];
    return 0;
}
