/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NetBSDBluetoothBackend.h"
#include <unistd.h>

/* The NetBSD backend against a stand-in for netbsd-bluetooth. The lists
   and the parsing are the parent's (t_NextBSDBackend); this checks what
   differs, the pairing, where answering is what pairs. */

static NSString *dir;

static NSString *calls(void)
{
    NSString *path = [dir stringByAppendingPathComponent:@"calls"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    return text ?: @"";
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
           [NSString stringWithFormat:@"t_NetBSDBackend.%d", getpid()]];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    /* 11: a mouse, pairs at once; 33: a keyboard; 55: asks for its PIN,
       1234; anything else does not answer. */
    NSString *script = [NSString stringWithFormat:
        @"#!/bin/sh\necho \"$*\" >> '%@/calls'\ncase \"$1 $2 $3\" in\n"
        @"'pair 11:11:11:11:11:11 --no-prompt') echo paired ;;\n"
        @"'pair 33:33:33:33:33:33 --no-prompt')\n"
        @"  echo 'address=33:33:33:33:33:33 method=passkey-display passkey=0427 expires=45'; exit 3 ;;\n"
        @"'pair 55:55:55:55:55:55 --no-prompt')\n"
        @"  echo 'address=55:55:55:55:55:55 method=pin passkey= expires=45'; exit 3 ;;\n"
        @"'confirm 33:33:33:33:33:33 0427'|'confirm 55:55:55:55:55:55 1234') echo paired ;;\n"
        @"confirm*) echo 'bluetooth: confirm: the device refused' >&2; exit 1 ;;\n"
        @"*) echo \"bluetooth: $1: the device does not answer\" >&2; exit 1 ;;\nesac\n", dir];
    NSString *tool = [dir stringByAppendingPathComponent:@"netbsd-bluetooth"];
    [script writeToFile:tool atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [fm setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                  forKey:NSFilePosixPermissions]
         ofItemAtPath:tool error:NULL];
    NetBSDBluetoothBackend *backend = [[[NetBSDBluetoothBackend alloc] initWithToolPath:tool] autorelease];

    START_SET("pairing")
    {
        BluetoothPairingStep *step = [backend pairDevice:@"11:11:11:11:11:11"];
        PASS([step state] == BluetoothPairingSucceeded, "a mouse pairs at once");

        step = [backend pairDevice:@"33:33:33:33:33:33"];
        PASS([step state] == BluetoothPairingWaitingForDevice && [[step passkey] isEqualToString:@"0427"],
             "the digits to type on a keyboard are shown, a leading zero included");
        calls();
        step = [backend continuePairingWithDevice:@"33:33:33:33:33:33" step:step reply:nil];
        PASS([step state] == BluetoothPairingSucceeded, "and the pairing then runs");
        PASS_EQUAL(calls(), @"confirm 33:33:33:33:33:33 0427\n", "with the same digits, in one call");

        BluetoothPairingStep *asked = [backend pairDevice:@"55:55:55:55:55:55"];
        PASS([asked state] == BluetoothPairingNeedsAnswer && [asked method] == BluetoothPairingMethodPIN,
             "a device with a PIN of its own makes the pane ask");
        step = [backend continuePairingWithDevice:@"55:55:55:55:55:55" step:asked reply:@"9999"];
        PASS([step state] == BluetoothPairingFailed, "a wrong PIN fails at once");
        PASS_EQUAL([step message], @"The device refused", "and says why");
        step = [backend continuePairingWithDevice:@"55:55:55:55:55:55" step:asked reply:@"1234"];
        PASS([step state] == BluetoothPairingSucceeded, "the right one pairs");

        calls();
        step = [backend cancelPairingWithDevice:@"55:55:55:55:55:55" step:asked];
        PASS([step state] == BluetoothPairingFailed && [calls() length] == 0,
             "cancelling contacts nobody, so it asks for no password");

        step = [backend pairDevice:@"66:66:66:66:66:66"];
        PASS_EQUAL([step message], @"The device does not answer", "a device out of range is named as such");
    }
    END_SET("pairing")

    [fm removeItemAtPath:dir error:NULL];
    [arp release];
    return 0;
}
