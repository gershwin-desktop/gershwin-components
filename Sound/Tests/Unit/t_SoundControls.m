/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ObjectTesting.h"
#import <Foundation/Foundation.h>
#include "../../SoundControls.c"

/* gnustep-2.0 makes short @"" literals tagged objects: one long literal
   keeps the constant string section the runtime links against. */
static NSString *const suiteName = @"sound controls of OpenBSD and NetBSD";

/* A stereo codec, a second sound device, two that are not there, and a
   program with a volume of its own. */
static const SoundControl stereo[] = {
	{ 1, SoundControlNumber, 255, 204, 0, "", "output", "level", "", "" },
	{ 2, SoundControlNumber, 255, 102, 1, "", "output", "level", "", "" },
	{ 3, SoundControlSwitch, 1, 1, 0, "", "output", "mute", "", "" },
	{ 4, SoundControlSwitch, 1, 1, 1, "", "output", "mute", "", "" },
	{ 5, SoundControlNumber, 127, 0, 0, "app", "output", "level", "", "" },
	{ 6, SoundControlChoice, 1, 1, -1, "", "server", "device", "0", "HD-Audio" },
	{ 7, SoundControlChoice, 1, 0, -1, "", "server", "device", "1", "USB Headset" },
	{ 8, SoundControlChoice, 1, 0, -1, "", "server", "device", "2", "" },
	{ 9, SoundControlChoice, 1, 0, -1, "", "server", "device", "3", "" },
};
#define STEREO ((int)(sizeof(stereo) / sizeof(stereo[0])))

/* What sndiod offers for a device without a volume of its own. */
static const SoundControl software[] = {
	{ 1, SoundControlNumber, 127, 127, -1, "", "output", "level", "", "" },
	{ 2, SoundControlChoice, 1, 1, -1, "", "server", "device", "0", "" },
};

/* Two starts, the second with another USB device. */
static const char *messages =
    "azalia0 at pci0 dev 31 function 3 \"Intel 300 Series HD Audio\" rev 0x30: msi\n"
    "azalia0: codecs: Realtek ALC225, Intel/0x280b, using Realtek ALC225\n"
    "audio0 at azalia0\n"
    "uaudio0 at uhub0 port 5 configuration 1 interface 1 \"Old Speakers\" rev 1.00/0.00 addr 2\n"
    "uaudio0: class v1, full-speed, sync, channels: 2 play, 0 rec, 3 ctls\n"
    "uaudio0 detached\n"
    "azalia1: codecs: Realtek ALC887\n"
    "azalia10: codecs: Realtek ALC1220\n"
    "uaudio0 at uhub0 port 5 configuration 1 interface 1 \"Maker Headset\" rev 1.00/0.00 addr 2";

int
main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	SoundControlsDevice devices[4];
	unsigned int addr[SOUND_CONTROLS_MAX], value[SOUND_CONTROLS_MAX];
	float l = -1, r = -1;

	NSLog(@"%@", suiteName);

	START_SET("levels and mute")
	PASS(SoundControlsLevels(stereo, STEREO, "output", &l, &r) == 2
	     && l == 0.8f && r == 0.4f, "each channel has its own level");
	PASS(SoundControlsLevels(software, 2, "output", &l, &r) == 1
	     && l == 1.0f && r == 1.0f, "one level serves both channels");
	PASS(SoundControlsLevels(stereo, STEREO, "input", &l, &r) == 0,
	     "a device that records nothing has no input level");
	PASS(SoundControlsLevels(stereo, -1, "output", &l, &r) == 0,
	     "no answer from sndiod is no level");
	PASS(SoundControlsMuted(stereo, STEREO, "output") == 1, "muted");
	PASS(SoundControlsMuted(software, 2, "output") == -1, "no mute switch");
	END_SET("levels and mute")

	START_SET("changes")
	PASS(SoundControlsSetLevels(stereo, STEREO, "output", 1.0f, 0.5f, addr, value) == 2
	     && addr[0] == 1 && value[0] == 255 && addr[1] == 2 && value[1] == 128,
	     "each channel is set, a program's own volume is not");
	PASS(SoundControlsSetLevels(software, 2, "output", 0.0f, 0.5f, addr, value) == 1
	     && value[0] == 64, "a single level gets the louder channel");
	PASS(SoundControlsSetLevels(software, 2, "output", 7.0f, 7.0f, addr, value) == 1
	     && value[0] == 127, "never above the maximum");
	PASS(SoundControlsSetMuted(stereo, STEREO, "output", 0, addr, value) == 2
	     && addr[0] == 3 && value[0] == 0 && addr[1] == 4 && value[1] == 0,
	     "every channel is unmuted");
	PASS(SoundControlsSetMuted(software, 2, "output", 1, addr, value) == 0,
	     "nothing to set without a mute switch");
	END_SET("changes")

	START_SET("devices")
	PASS(SoundControlsDevices(stereo, STEREO, devices, 4) == 2, "missing devices are left out");
	PASS(strcmp(devices[0].choice, "0") == 0 && devices[0].inUse
	     && strcmp(devices[0].name, "HD-Audio") == 0, "the device in use");
	PASS(strcmp(devices[1].choice, "1") == 0 && !devices[1].inUse
	     && strcmp(devices[1].name, "USB Headset") == 0, "the other one");
	PASS(SoundControlsDevices(software, 2, devices, 4) == 1,
	     "the device in use is listed without a name");
	PASS(SoundControlsSetDevice(stereo, STEREO, "1", addr, value) == 1
	     && addr[0] == 7 && value[0] == 1, "choosing a device");
	PASS(SoundControlsSetDevice(stereo, STEREO, "9", addr, value) == 0,
	     "a device that is not there");
	END_SET("devices")

	START_SET("hardware names")
	char name[32];
	PASS(SoundHardwareName(messages, "azalia0", name, sizeof(name))
	     && strcmp(name, "Realtek ALC225") == 0, "the codec in use of several");
	PASS(SoundHardwareName(messages, "azalia1", name, sizeof(name))
	     && strcmp(name, "Realtek ALC887") == 0, "the only codec, not azalia10's");
	PASS(SoundHardwareName(messages, "uaudio0", name, sizeof(name))
	     && strcmp(name, "Maker Headset") == 0, "the USB device found last");
	PASS(SoundHardwareName(messages, "azalia1", name, 8)
	     && strcmp(name, "Realtek") == 0, "a long name is cut");
	PASS(!SoundHardwareName(messages, "auich0", name, sizeof(name))
	     && !SoundHardwareName(messages, "", name, sizeof(name)),
	     "a device the messages do not name");
	END_SET("hardware names")

	[pool release];
	return 0;
}
