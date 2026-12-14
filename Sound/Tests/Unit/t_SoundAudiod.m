/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ObjectTesting.h"
#import <Foundation/Foundation.h>
#include "../../SoundAudiod.c"

/* The kernel lists its pcm devices, then the userspace ones (virtual_oss),
   among them audiod's own mixer "dsp" and bluetoothd's "dsp.bt0". */
static const char *mixed =
    "Installed devices:\n"
    "pcm0: <NVIDIA (0x00a6) (HDMI/DP 8ch)> (play)\n"
    "pcm1: <NVIDIA (0x00a6) (HDMI/DP 8ch)> (play)\n"
    "pcm2: <Realtek ALC897 (Analog)> (play/rec) default\n"
    "\tsnddev flags=0x2e6<AUTOVCHAN,SOFTPCM>\n"
    "pcm3: <USB audio> (rec)\n"
    "Installed devices from userspace:\n"
    "vtestA: <virtual_oss device> (play/rec)\n"
    "dsp: <virtual_oss device> (play/rec)\n"
    "dsp.bt0: <virtual_oss device> (play/rec)\n"
    "vtestB: <virtual_oss device> (play/rec)\n";

static const char *verbose =
    "Installed devices:\n"
    "pcm0: <Realtek ALC257 (Analog)> (1p:1v/1r:1v) default\n"
    "pcm1: <Webcam> (0p:0v/1r:0v)\n"
    "pcm2: <Idle> (0p:0v/0r:0v)\n";

/* gnustep-2.0 makes short @"" literals tagged objects: one long literal
   keeps the constant string section the runtime links against. */
static NSString *const suiteName = @"audiod device names and gains";

/* What scutil prints for a headset bluetoothd plays to. */
static const char *device =
    "<dictionary> {\n"
    "  Address : 41:42:29:BE:36:8B\n"
    "  Connected : TRUE\n"
    "  Name : Swiss Peak Speaker\n"
    "  Profiles : <array> {\n"
    "    0 : A2DP\n"
    "  }\n"
    "}\n";

static const char *empty =
    "No devices installed.\n"
    "No devices installed from userspace.\n";

int
main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	SoundAudiodDevice d[SoundAudiodMaxDevices];
	int n;

	NSLog(@"%@", suiteName);

	START_SET("audiod's device names")
	n = SoundAudiodParseSndstat(mixed, NULL, 0, d, SoundAudiodMaxDevices);
	PASS(n == 6, "the mixer and bluetoothd's headset mixers are left out");
	PASS(strcmp(d[0].ident, "pcm0") == 0 && d[0].unit == 0
	     && d[0].userspace == 0, "a kernel device has its unit");
	PASS(strcmp(d[0].name, "NVIDIA (0x00a6) (HDMI/DP 8ch)") == 0,
	     "the first of several alike is named by its description");
	PASS(strcmp(d[1].name, "NVIDIA (0x00a6) (HDMI/DP 8ch) #2") == 0,
	     "the second alike gets \" #2\", as audiod names it");
	PASS(strcmp(d[1].desc, "NVIDIA (0x00a6) (HDMI/DP 8ch)") == 0,
	     "the description stays without the number");
	PASS(d[2].play && d[2].record, "play/rec is both directions");
	PASS(strcmp(d[2].name, "Realtek ALC897 (Analog)") == 0,
	     "the trailing \"default\" is not part of the name");
	PASS(!d[3].play && d[3].record, "(rec) is an input only");
	PASS(strcmp(d[4].ident, "vtestA") == 0 && d[4].userspace
	     && d[4].unit == -1, "a userspace device has no unit");
	PASS(strcmp(d[4].name, "virtual_oss device") == 0,
	     "the first virtual_oss device is named by its description");
	PASS(strcmp(d[5].ident, "vtestB") == 0
	     && strcmp(d[5].name, "virtual_oss device #2") == 0,
	     "the mixer and the headset do not count towards the number");
	END_SET("audiod's device names")

	START_SET("Bluetooth headsets")
	SoundAudiodHeadset h[2];
	memset(h, 0, sizeof(h));
	strcpy(h[0].node, "dsp.bt0");
	strcpy(h[0].name, "Swiss Peak Speaker");
	strcpy(h[0].address, "41:42:29:BE:36:8B");
	n = SoundAudiodParseSndstat(mixed, h, 1, d, SoundAudiodMaxDevices);
	PASS(n == 7, "a headset bluetoothd plays to is listed");
	PASS(strcmp(d[5].ident, "dsp.bt0") == 0
	     && strcmp(d[5].name, "Swiss Peak Speaker") == 0
	     && d[5].bluetooth, "it is named after the headset, as audiod names it");
	PASS(d[5].play && !d[5].record,
	     "without hands-free it only plays, whatever sndstat says");
	PASS(strcmp(d[6].name, "virtual_oss device #2") == 0,
	     "it does not count as another virtual_oss device");
	h[0].handsfree = 1;
	n = SoundAudiodParseSndstat(mixed, h, 1, d, SoundAudiodMaxDevices);
	PASS(d[5].record, "with hands-free up it records too");
	strcpy(h[0].node, "dsp.bt1");
	PASS(SoundAudiodParseSndstat(mixed, h, 1, d, SoundAudiodMaxDevices) == 6,
	     "a headset mixer bluetoothd does not report is left out");
	END_SET("Bluetooth headsets")

	START_SET("scutil values")
	char value[64];
	PASS(SoundAudiodScutilValue(device, "Name", value, sizeof(value))
	     && strcmp(value, "Swiss Peak Speaker") == 0, "a string value");
	PASS(SoundAudiodScutilValue(device, "Connected", value, sizeof(value))
	     && strcmp(value, "TRUE") == 0, "a boolean value");
	PASS(!SoundAudiodScutilValue(device, "0", value, sizeof(value)),
	     "a nested key is not the dictionary's own");
	PASS(!SoundAudiodScutilValue(device, "Node", value, sizeof(value)),
	     "a missing key is not found");
	PASS(!SoundAudiodScutilValue("  no keys.\n", "Name", value, sizeof(value)),
	     "scutil's answer for nothing has no values");
	END_SET("scutil values")

	START_SET("verbose sndstat")
	n = SoundAudiodParseSndstat(verbose, NULL, 0, d, SoundAudiodMaxDevices);
	PASS(n == 2, "a device that neither plays nor records is left out");
	PASS(d[0].play && d[0].record, "1p/1r is both directions");
	PASS(!d[1].play && d[1].record, "0p/1r is an input only");
	END_SET("verbose sndstat")

	START_SET("no devices")
	PASS(SoundAudiodParseSndstat(empty, NULL, 0, d, SoundAudiodMaxDevices) == 0,
	     "nothing installed is no devices");
	PASS(SoundAudiodParseSndstat(mixed, NULL, 0, d, 2) == 2,
	     "never more than asked for");
	END_SET("no devices")

	START_SET("finding the device audiod uses")
	n = SoundAudiodParseSndstat(mixed, NULL, 0, d, SoundAudiodMaxDevices);
	PASS(SoundAudiodIndexOfName(d, n, "virtual_oss device #2", 1) == 5,
	     "an output is found by audiod's name");
	PASS(SoundAudiodIndexOfName(d, n, "USB audio", 1) == -1,
	     "an input only is no output");
	PASS(SoundAudiodIndexOfName(d, n, "USB audio", 0) == 3,
	     "but it is an input");
	PASS(SoundAudiodIndexOfName(d, n, "", 1) == -1,
	     "an empty name is no device");
	PASS(SoundAudiodIndexOfName(d, n, "Gone", 1) == -1,
	     "a name that is not there is no device");
	END_SET("finding the device audiod uses")

	START_SET("virtual_oss gain steps")
	PASS(SoundAudiodVolumeForShift(0) == 100, "0 dB is full volume");
	PASS(SoundAudiodVolumeForShift(3) == 100, "a boost is still full");
	PASS(SoundAudiodVolumeForShift(-4) == 50, "-24 dB is half way");
	PASS(SoundAudiodVolumeForShift(-7) == 13, "12.5 rounds up");
	PASS(SoundAudiodVolumeForShift(-31) == 0, "the lowest shift is silence");
	PASS(SoundAudiodShiftForVolume(100) == 0, "100 is 0 dB");
	PASS(SoundAudiodShiftForVolume(0) == SoundAudiodSilentShift,
	     "0 is silence");
	PASS(SoundAudiodShiftForVolume(50) == -4, "50 is -24 dB");
	PASS(SoundAudiodShiftForVolume(52) == -4 && SoundAudiodShiftForVolume(48) == -4,
	     "a volume takes the nearest step");
	PASS(SoundAudiodShiftForVolume(24) == -6
	     && SoundAudiodShiftForVolume(SoundAudiodVolumeForShift(-6)) == -6,
	     "the same volume again stays on its step (a slider sends it twice)");
	PASS(SoundAudiodShiftForVolume(10) == -7,
	     "10 is the last audible step, -42 dB");
	PASS(SoundAudiodShiftForVolume(5) == SoundAudiodSilentShift,
	     "below the last step is silence");
	END_SET("virtual_oss gain steps")

	[pool release];
	return 0;
}
