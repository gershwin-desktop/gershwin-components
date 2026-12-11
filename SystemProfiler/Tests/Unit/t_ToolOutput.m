/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SPToolOutput.h"

static NSArray *row(NSString *label, NSString *value)
{
  return [NSArray arrayWithObjects:label, value, nil];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("lspci -mm")
  NSString *lspci =
    @"00:00.0 \"Host bridge\" \"Intel Corporation\" \"Device 0d57\" -p00 \"\" \"\"\n"
    @"00:01.0 \"Unassigned class [ffff]\" \"Red Hat, Inc.\" \"Virtio 1.0 balloon\" -r01 -p00 \"Red Hat, Inc.\" \"Virtio 1.0 balloon\"\n"
    @"00:08.0 \"Ethernet controller\" \"Red Hat, Inc.\" \"Virtio 1.0 network device\" -r01 -p00 \"Red Hat, Inc.\" \"Virtio 1.0 network device\"\n"
    @"\n";
  NSArray *rows = [SPToolOutput pciRowsFromLspciMachineOutput:lspci];
  PASS([rows count] == 3, "one row per device, none for the empty line");
  PASS_EQUAL([rows objectAtIndex:0],
             row(@"Host bridge:", @"Intel Corporation Device 0d57 (slot 00:00.0)"),
             "the class labels the vendor, device and slot");
  PASS_EQUAL([rows objectAtIndex:1],
             row(@"Other device:", @"Red Hat, Inc. Virtio 1.0 balloon (slot 00:01.0)"),
             "an unassigned class reads as another device; options are skipped");
  PASS_EQUAL([[rows objectAtIndex:2] objectAtIndex:0], @"Ethernet controller:",
             "quoted fields keep their spaces");
  PASS([[SPToolOutput pciRowsFromLspciMachineOutput:@"garbage"] count] == 0,
       "a line without the quoted fields gives no row");
  END_SET("lspci -mm")

  START_SET("xrandr --query")
  NSString *virtualScreen =
    @"Screen 0: minimum 1 x 1, current 1280 x 800, maximum 1280 x 800\n"
    @"screen connected primary 1280x800+0+0 0mm x 0mm\n"
    @"   1280x800       0.00* \n";
  NSArray *rows = [SPToolOutput displayRowsFromXrandrOutput:virtualScreen];
  PASS_EQUAL(rows, ([NSArray arrayWithObjects:
                     row(@"Screen 0:", @"1280 x 800"),
                     row(@"", @""),
                     row(@"Display screen:", @"1280 x 800"),
                     row(@"Main Display:", @"Yes"),
                     nil]),
             "a virtual screen has no size and no refresh rate");

  NSString *laptop =
    @"Screen 0: minimum 320 x 200, current 1920 x 1080, maximum 16384 x 16384\n"
    @"eDP-1 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 344mm x 194mm\n"
    @"   1920x1080     60.02*+  59.93    48.02  \n"
    @"   1680x1050     59.88  \n"
    @"HDMI-1 disconnected (normal left inverted right x axis y axis)\n"
    @"   1280x720      60.00  \n";
  rows = [SPToolOutput displayRowsFromXrandrOutput:laptop];
  PASS_EQUAL(rows, ([NSArray arrayWithObjects:
                     row(@"Screen 0:", @"1920 x 1080"),
                     row(@"", @""),
                     row(@"Display eDP-1:", @"1920 x 1080"),
                     row(@"Main Display:", @"Yes"),
                     row(@"Size:", @"34 x 19 cm"),
                     row(@"Refresh Rate:", @"60 Hz"),
                     nil]),
             "a connected panel shows size and rate; a disconnected port is left out");
  PASS([[SPToolOutput displayRowsFromXrandrOutput:@""] count] == 0,
       "no output gives no rows");
  END_SET("xrandr --query")

  START_SET("NextBSD bluetooth status")
  NSString *status =
    @"state:         active\n"
    @"power:         on\n"
    @"discoverable:  off\n"
    @"auto-connect:  on\n"
    @"paired:        3\n"
    @"audio:         switch to a headset that connects on, be a speaker off\n"
    @"  B8:D5:0B:12:34:56  playing to it via /dev/dsp.bt0\n"
    @"firmware:      ugen0.3 8087:0a2b loaded\n"
    @"connected:     MX Master 3 F4:73:35:12:34:56/random (HOGP), battery 64%\n"
    @"connected:     Beats Studio B8:D5:0B:12:34:56 (A2DPSink,AVRCP,HFP)\n"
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
    @"  state:       off\n";
  NSArray *rows = [SPToolOutput bluetoothRowsFromNextBSDStatus:status exitStatus:0];
  PASS_EQUAL(rows, ([NSArray arrayWithObjects:
                     row(@"Bluetooth Service:", @"active"),
                     row(@"Controller:", @"ubt0"),
                     row(@"Transport:", @"USB 8087:0a2b"),
                     row(@"Controller State:", @"on"),
                     row(@"Adapter Address:", @"A4:34:D9:01:02:03"),
                     row(@"Adapter Name:", @"thinkpad-t460s"),
                     row(@"Powered:", @"Yes"),
                     row(@"Discoverable:", @"Yes (scanning)"),
                     row(@"Features:", @"SSP LE EIR"),
                     row(@"Firmware:", @"ugen0.3 8087:0a2b loaded"),
                     row(@"Paired Devices:", @"3"),
                     row(@"Connected Devices:", @"2"),
                     nil]),
             "the service, the first controller, firmware and device counts; audio lines are skipped");

  rows = [SPToolOutput bluetoothRowsFromNextBSDStatus:
          @"state:         idle (no controller)\npower:         on\npaired:        0\ncontrollers:   none\n"
                                           exitStatus:0];
  PASS_EQUAL(rows, ([NSArray arrayWithObjects:
                     row(@"Bluetooth Service:", @"idle (no controller)"),
                     row(@"Controller:", @"None"),
                     row(@"Paired Devices:", @"0"),
                     row(@"Connected Devices:", @"0"),
                     nil]),
             "a running service without a controller");

  rows = [SPToolOutput bluetoothRowsFromNextBSDStatus:
          @"bluetooth: cannot reach org.nextbsd.bluetooth - is bluetoothd running?\n" exitStatus:1];
  PASS_EQUAL(rows, ([NSArray arrayWithObject:row(@"Bluetooth Service:", @"Not running")]),
             "an unreachable bluetoothd reads as the service not running");
  rows = [SPToolOutput bluetoothRowsFromNextBSDStatus:@"bluetooth: RPC failed\n" exitStatus:1];
  PASS_EQUAL(rows, ([NSArray arrayWithObject:row(@"Bluetooth Service:", @"Not running")]),
             "so does a daemon that died during the call");
  rows = [SPToolOutput bluetoothRowsFromNextBSDStatus:@"" exitStatus:127];
  PASS_EQUAL(rows, ([NSArray arrayWithObject:row(@"Bluetooth:", @"Not available")]),
             "a command that did not run");
  END_SET("NextBSD bluetooth status")

  [pool release];
  return 0;
}
