/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NextBSDBluetoothOutputParser.h"
#include <stdio.h>

/* Rows are made with the very printf formats bluetooth(8) uses
   (nextbsd-userland src/Bluetooth/bluetooth.c), so the byte padding and
   cutting are the tool's. */
static void appendf(NSMutableData *data, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void appendf(NSMutableData *data, const char *format, ...)
{
    char buf[512];
    va_list ap;
    va_start(ap, format);
    int n = vsnprintf(buf, sizeof(buf), format, ap);
    va_end(ap);
    [data appendBytes:buf length:(NSUInteger)n];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("status")
    {
        NSString *status =
            @"state:         active\n"
            @"power:         on\n"
            @"discoverable:  off\n"
            @"auto-connect:  on\n"
            @"paired:        3\n"
            @"audio:         switch to a headset that connects on, be a speaker off\n"
            @"  B8:D5:0B:12:34:56  playing to it via /dev/dsp.bt0, AVRCP, volume 80/127\n"
            @"firmware:      ugen0.3 8087:0a2b loaded\n"
            @"connected:     Beats Studio B8:D5:0B:12:34:56 (A2DPSink,AVRCP,HFP), battery 80%\n"
            @"\n"
            @"controller:    ubt0\n"
            @"  transport:   USB 8087:0a2b\n"
            @"  state:       on\n"
            @"  address:     A4:34:D9:01:02:03\n"
            @"  name:        thinkpad-t460s\n"
            @"  powered:     on\n"
            @"  discoverable: on (scanning)\n"
            @"  features:    SSP LE EIR\n"
            @"\n"
            @"controller:    ubt1\n"
            @"  state:       off\n"
            @"  powered:     off\n";
        BluetoothAdapterState *s = [NextBSDBluetoothOutputParser adapterStateFromStatusOutput:status];
        PASS(s != nil, "a controller is found");
        PASS([s powered], "the first controller's powered flag is read");
        PASS([s discoverable], "discoverable is read past its \"(scanning)\"");
        PASS_EQUAL([s address], @"A4:34:D9:01:02:03", "address is read");
        PASS_EQUAL([s name], @"thinkpad-t460s", "name is read");
        PASS([s note] == nil, "a working controller has no note");

        NSDictionary *batteries = [NextBSDBluetoothOutputParser batteriesFromStatusOutput:
            [status stringByAppendingString:
             @"connected:     MX (Master) 3 F4:73:35:12:34:56/random (HOGP), battery 64%\n"
             @"connected:     Keys C8:2E:47:11:22:33/random (HOGP)\n"]];
        PASS([batteries count] == 2, "each connected device with a battery is read");
        PASS_EQUAL([batteries objectForKey:@"B8:D5:0B:12:34:56"], [NSNumber numberWithInt:80],
                   "a headset's battery");
        PASS_EQUAL([batteries objectForKey:@"F4:73:35:12:34:56/random"], [NSNumber numberWithInt:64],
                   "a name with parentheses does not hide the address");

        PASS([NextBSDBluetoothOutputParser adapterStateFromStatusOutput:
              @"state:         idle (no controller)\npower:         on\npaired:        0\ncontrollers:   none\n"] == nil,
             "no controller gives nil");

        s = [NextBSDBluetoothOutputParser adapterStateFromStatusOutput:
             @"state:         active\npower:         on\n\ncontroller:    ubt0\n"
             @"  transport:   USB 8087:0026\n  state:       loading firmware\n"];
        PASS(s != nil && ![s powered], "a controller loading firmware is there but not on");
        PASS([[s note] rangeOfString:@"firmware"].location != NSNotFound, "and the note says why");

        s = [NextBSDBluetoothOutputParser adapterStateFromStatusOutput:
             @"controller:    ubt0\n  state:       off\n  powered:     off\n  discoverable: off\n"];
        PASS(s != nil && ![s powered] && ![s discoverable] && [s note] == nil, "a controller turned off");
    }
    END_SET("status")

    START_SET("list")
    {
        NSMutableData *list = [NSMutableData data];
        appendf(list, "%-24s %-24s %-6s %-8s %-4s %-12s %s\n",
                "ADDRESS", "NAME", "CLASS", "LINK", "AUTO", "STATE", "PROFILES");
        appendf(list, "%-24s %-24.24s %06x %-8s %-4s %-12s %s\n",
                "F4:73:35:12:34:56/random", "MX Master 3", 0, "LE", "yes", "connected", "HOGP");
        appendf(list, "%-24s %-24.24s %06x %-8s %-4s %-12s %s\n",
                "B8:D5:0B:12:34:56", "Beats Studio Pro Wireless Headphones", 0x240418, "BR/EDR", "no",
                "disconnected", "-");
        /* "Kopfhoerer" with an o-umlaut, cut by %.24s in the middle of the
           umlaut's two bytes. */
        appendf(list, "%-24s %-24.24s %06x %-8s %-4s %-12s %s\n",
                "11:22:33:44:55:66", "Bose QuietComfort Kopfh\xc3\xb6rer", 0x240404, "BR/EDR", "yes",
                "connected", "A2DPSink,AVRCP");
        NSArray *devices = [NextBSDBluetoothOutputParser devicesFromListOutput:list];
        PASS([devices count] == 3, "three paired devices are read");

        BluetoothDevice *mouse = [devices objectAtIndex:0];
        PASS_EQUAL([mouse address], @"F4:73:35:12:34:56/random", "an LE random address keeps its suffix");
        PASS_EQUAL([mouse name], @"MX Master 3", "the name is read");
        PASS(![mouse nameTruncated], "a short name is whole");
        PASS([mouse paired] && [mouse connected] && [mouse trusted], "paired, connected, auto-connect");
        PASS_EQUAL([mouse profiles], @"HOGP", "the profiles are read");
        PASS([mouse kind] == nil, "an LE device has no class in the list");

        BluetoothDevice *beats = [devices objectAtIndex:1];
        PASS_EQUAL([beats name], @"Beats Studio Pro Wireles", "a long name is cut where the tool cuts it");
        PASS([beats nameTruncated], "and known to be cut");
        PASS_EQUAL([beats displayName], @"Beats Studio Pro Wireles...", "so it is never shown as if whole");
        PASS_EQUAL([beats kind], @"Headphones", "the class gives the kind");
        PASS(![beats connected] && ![beats trusted], "disconnected, no auto-connect");
        PASS([beats profiles] == nil, "no profiles");

        BluetoothDevice *cut = [devices objectAtIndex:2];
        PASS_EQUAL([cut name], @"Bose QuietComfort Kopfh", "a name cut inside a character loses that character only");
        PASS([cut nameTruncated], "and is known to be cut too");
        PASS_EQUAL([cut kind], @"Headset", "columns after a cut name are still found");
        PASS([cut connected] && [cut trusted], "and read");
        PASS_EQUAL([cut profiles], @"A2DPSink,AVRCP", "up to the last one");

        NSData *none = [@"no paired devices\n" dataUsingEncoding:NSUTF8StringEncoding];
        PASS([[NextBSDBluetoothOutputParser devicesFromListOutput:none] count] == 0, "no paired devices");
    }
    END_SET("list")

    START_SET("scan")
    {
        NSMutableData *scan = [NSMutableData data];
        appendf(scan, "%-24s %-28s %-15s %-6s %-12s %s\n", "ADDRESS", "NAME", "CLASS", "LINK", "SIGNAL", "PAIRED");
        appendf(scan, "%-24s %-28.28s %-15s %-6s %-12s %s\n",
                "C8:2E:47:11:22:33/random", "MX Keys", "keyboard", "LE", "**   -64", "no");
        appendf(scan, "%-24s %-28.28s %-15s %-6s %-12s %s\n",
                "B8:D5:0B:12:34:56", "Beats Studio", "hifi audio", "BR/EDR", "***  -55", "yes");
        appendf(scan, "%-24s %-28.28s %-15s %-6s %-12s %s\n",
                "00:11:22:33:44:55", "-", "-", "dual", "-", "no");
        NSArray *found = [NextBSDBluetoothOutputParser devicesFromScanOutput:scan];
        PASS([found count] == 3, "three devices are found");
        PASS_EQUAL([(BluetoothDevice *)[found objectAtIndex:0] kind], @"Keyboard", "the tool's kind is shown capitalized");
        PASS(![[found objectAtIndex:0] paired], "not paired");
        PASS_EQUAL([(BluetoothDevice *)[found objectAtIndex:1] kind], @"Hi-Fi Audio", "a kind with a space is kept whole");
        PASS([[found objectAtIndex:1] paired], "paired is read");
        PASS([[found objectAtIndex:2] name] == nil && [(BluetoothDevice *)[found objectAtIndex:2] kind] == nil,
             "\"-\" means unknown");
        PASS_EQUAL([[found objectAtIndex:2] displayName], @"00:11:22:33:44:55", "and the address stands in");

        /* Taken verbatim from bluetoothd on a Raspberry Pi 500: a name with
           no-break spaces, which the tool pads in bytes, an LE device with
           no stars in its signal, and one with no name at all. */
        const char *pi =
            "ADDRESS                  NAME                         CLASS           LINK   SIGNAL       PAIRED\n"
            "10:CE:02:6F:A6:8A        Echo Show\302\240" "5 (2.\302\240Gen.)-89L  speaker         BR/EDR *    -75     no\n"
            "DE:B6:44:46:31:69/random Govee_H6022_3169             -               LE          -84     no\n"
            "0D:35:D4:71:65:BE/random -                            -               LE     *    -74     no\n";
        NSArray *real = [NextBSDBluetoothOutputParser devicesFromScanOutput:
                         [NSData dataWithBytes:pi length:strlen(pi)]];
        PASS([real count] == 3, "every device bluetoothd printed is found");
        PASS_EQUAL([[real objectAtIndex:0] name], @"Echo Show 5 (2. Gen.)-89L",
                   "a name with no-break spaces is read whole");
        PASS_EQUAL([(BluetoothDevice *)[real objectAtIndex:0] kind], @"Speaker", "and the columns after it");
        PASS_EQUAL([[real objectAtIndex:1] address], @"DE:B6:44:46:31:69/random", "an LE random address");
        PASS_EQUAL([[real objectAtIndex:1] name], @"Govee_H6022_3169", "a signal without stars still parses");
        PASS([[real objectAtIndex:2] name] == nil, "an unnamed LE device has no name");
        PASS_EQUAL([[real objectAtIndex:2] listTitle], @"0D:35:D4:71:65:BE/random", "and is listed by its address once");

        NSData *none = [@"no devices found\n" dataUsingEncoding:NSUTF8StringEncoding];
        PASS([[NextBSDBluetoothOutputParser devicesFromScanOutput:none] count] == 0, "no devices found");
        PASS([[NextBSDBluetoothOutputParser devicesFromScanOutput:nil] count] == 0, "no output");
    }
    END_SET("scan")

    START_SET("device")
    {
        BluetoothDevice *d = [[[BluetoothDevice alloc] init] autorelease];
        [d setName:@"Beats Studio Pro Wireles"];
        [NextBSDBluetoothOutputParser applyDeviceOutput:
            @"B8:D5:0B:12:34:56\n"
            @"  name:        Beats Studio Pro Wireless Headphones\n"
            @"  class:       240418 headphones\n"
            @"  paired:      yes\n"
            @"  state:       connected\n"
            @"  controller:  ubt0\n"
            @"  signal:      ***  -58 dBm\n"
            @"  profiles:    A2DPSink,AVRCP,HFP\n"
            @"  battery:     80% (hands-free)\n"
                                              toDevice:d];
        PASS_EQUAL([d name], @"Beats Studio Pro Wireless Headphones", "the whole name replaces the cut one");
        PASS(![d nameTruncated], "and is whole");
        PASS([d paired] && [d connected], "paired and connected");
        PASS_EQUAL([d kind], @"Headphones", "the class gives the kind");
        PASS_EQUAL([d profiles], @"A2DPSink,AVRCP,HFP", "profiles are read");
        PASS([d batteryPercent] == 80, "the battery is read");

        [NextBSDBluetoothOutputParser applyDeviceOutput:
            @"B8:D5:0B:12:34:56\n  name:        -\n  paired:      no\n  state:       pairing\n"
                                              toDevice:d];
        PASS(![d paired] && ![d connected], "a device being paired is neither");
        PASS([d batteryPercent] == 80, "a device that stops reporting keeps its last battery reading");
        PASS_EQUAL([d name], @"Beats Studio Pro Wireless Headphones", "\"-\" does not erase a name");
    }
    END_SET("device")

    START_SET("pairing prompt")
    {
        BluetoothPairingStep *s = [NextBSDBluetoothOutputParser pairingStepFromPromptLine:
            @"address=B8:D5:0B:12:34:56 method=numeric-comparison passkey=042917 expires=58\n"];
        PASS([s state] == BluetoothPairingNeedsAnswer, "numeric comparison needs an answer");
        PASS([s method] == BluetoothPairingMethodNumericComparison, "of that method");
        PASS_EQUAL([s passkey], @"042917", "the number keeps its leading zero");
        PASS([s answerTimeout] == 58.0, "the expiry is read");

        s = [NextBSDBluetoothOutputParser pairingStepFromPromptLine:
            @"address=C8:2E:47:11:22:33/random method=passkey-display passkey=123456 expires=60"];
        PASS([s state] == BluetoothPairingWaitingForDevice, "passkey display waits for the device");
        PASS_EQUAL([s passkey], @"123456", "with the passkey to type there");

        s = [NextBSDBluetoothOutputParser pairingStepFromPromptLine:
            @"address=11:22:33:44:55:66 method=passkey-entry passkey= expires=60"];
        PASS([s method] == BluetoothPairingMethodPasskeyEntry && [s passkey] == nil,
             "passkey entry has no number to show");

        s = [NextBSDBluetoothOutputParser pairingStepFromPromptLine:
            @"address=11:22:33:44:55:66 method=pin passkey= expires=60"];
        PASS([s method] == BluetoothPairingMethodPIN && [s state] == BluetoothPairingNeedsAnswer, "a PIN");

        PASS([NextBSDBluetoothOutputParser pairingStepFromPromptLine:@"paired with 11:22:33:44:55:66"] == nil,
             "other output is not a prompt");
        PASS([NextBSDBluetoothOutputParser pairingStepFromPromptLine:
              @"address=11:22:33:44:55:66 method=telepathy passkey= expires=60"] == nil,
             "an unknown method is not guessed at");
        PASS([NextBSDBluetoothOutputParser pairingStepFromPromptLine:
              @"address=11:22:33:44:55:66 method=numeric-comparison passkey= expires=60"] == nil,
             "a comparison without a number cannot be shown");
    }
    END_SET("pairing prompt")

    START_SET("errors")
    {
        PASS_EQUAL([NextBSDBluetoothOutputParser messageFromErrorOutput:@"bluetooth: pair: pairing rejected\n"],
                   @"Pairing rejected", "the verb is dropped");
        PASS_EQUAL([NextBSDBluetoothOutputParser messageFromErrorOutput:@"bluetooth: adapter is powered off\n"],
                   @"Adapter is powered off", "a message without a verb is kept");
        PASS_EQUAL([NextBSDBluetoothOutputParser messageFromErrorOutput:
                    @"bluetooth: could not connect to B8:D5:0B:12:34:56\n"],
                   @"Could not connect to B8:D5:0B:12:34:56", "an address is not taken for a verb");
        PASS_EQUAL([NextBSDBluetoothOutputParser messageFromErrorOutput:
                    @"bluetooth: cannot reach org.nextbsd.bluetooth - is bluetoothd running?\n"],
                   @"The Bluetooth service is not running", "an unreachable daemon is said plainly");
        PASS([NextBSDBluetoothOutputParser messageFromErrorOutput:@""] == nil, "no output, no message");
        PASS([NextBSDBluetoothOutputParser errorOutputMeansServiceDown:@"bluetooth: RPC failed\n"],
             "a failed RPC means the daemon is gone");
        PASS(![NextBSDBluetoothOutputParser errorOutputMeansServiceDown:@"bluetooth: no Bluetooth adapters\n"],
             "no adapter is not the daemon being down");
        PASS(![NextBSDBluetoothOutputParser errorOutputMeansServiceDown:@"bluetooth: pair: pairing failed\n"],
             "nor is a failed pairing");
    }
    END_SET("errors")

    [arp release];
    return 0;
}
